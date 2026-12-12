import AppKit
import CoreImage
import Metal
import QuartzCore

extension MacOffscreen {
    /// Render the unshown view's own layer tree. A bitmap cache omits glass
    /// and can leave the conversation transparent when the inspector opens.
    func captureGlass(_ name: String, group: CGRect?, view: NSView, window: NSWindow) throws -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            print("Skipped \(name) glass rendering because Metal is unavailable")
            return false
        }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
        guard let layer = view.layer else { throw Failure("Missing hosting layer for \(name)") }
        let scale = window.backingScaleFactor
        // A flipped NSHostingView can have a negative backing origin.
        let pixels = CGRect(origin: .zero, size: view.convertToBacking(view.bounds).size)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(pixels.width), height: Int(pixels.height), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: descriptor),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw Failure("Could not allocate offscreen texture")
        }
        let renderer = CARenderer(mtlTexture: texture, options: [
            kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue
        ])
        let root = CALayer()
        root.bounds = pixels
        root.anchorPoint = .zero
        let previousParent = layer.superlayer
        let index = previousParent?.sublayers?.firstIndex(of: layer)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeFromSuperlayer()
        root.addSublayer(layer)
        root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        renderer.bounds = pixels
        renderer.layer = root
        CATransaction.commit()
        CATransaction.flush()
        defer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            renderer.layer = nil
            layer.removeFromSuperlayer()
            if let index { previousParent?.insertSublayer(layer, at: UInt32(index)) }
            CATransaction.commit()
            CATransaction.flush()
        }
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(pixels)
        renderer.render()
        renderer.endFrame()
        guard let fence = queue.makeCommandBuffer() else { throw Failure("No Metal command buffer") }
        fence.commit()
        fence.waitUntilCompleted()
        guard fence.status == .completed, let image = CIImage(mtlTexture: texture, options: [.colorSpace: space]) else {
            throw Failure("Could not read the glass frame")
        }
        let context = CIContext(mtlDevice: device)
        let url = output.appendingPathComponent(name + ".png")
        try context.writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: space)
        guard let group else { return true }
        let pill = window.convertToBacking(window.convertFromScreen(group))
        let detailAndPill = pill.union(pill.offsetBy(dx: -(group.height + 6) * scale, dy: 0))
        let closeUp = image.cropped(to: detailAndPill.insetBy(dx: -20 * scale, dy: -20 * scale).integral)
        try context.writePNGRepresentation(of: closeUp, to: output.appendingPathComponent(name + "-Controls.png"),
                                          format: .RGBA8, colorSpace: space)
        try checkOutline(name, image: image, context: context, pill: pill, scale: scale)
        return true
    }

    /// Compare the strongest vertical contrast between the two icon centers.
    /// The uniform header lets us locate each edge without assuming its color.
    private func checkOutline(_ name: String, image: CIImage, context: CIContext, pill: CGRect, scale: CGFloat) throws {
        for edge in [pill.minY, pill.maxY] {
            let strip = CGRect(x: pill.minX + pill.height / 2, y: edge - 3 * scale,
                               width: pill.width - pill.height, height: 6 * scale).integral
            let width = Int(strip.width), height = Int(strip.height)
            var values = [UInt8](repeating: 0, count: width * height)
            context.render(image, toBitmap: &values, rowBytes: width, bounds: strip,
                           format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
            var positions = [Int]()
            for x in 0..<width {
                let changes = (1..<height).map { y in
                    abs(Int(values[y * width + x]) - Int(values[(y - 1) * width + x]))
                }
                guard let peak = changes.max(), peak > 2, let position = changes.firstIndex(of: peak) else {
                    throw Failure("Missing \(name) glass edge in \(strip)")
                }
                positions.append(position)
            }
            // Allow one raster pixel for antialiasing.
            guard let low = positions.min(), let high = positions.max(), high - low <= 1 else {
                throw Failure("Uneven \(name) glass edge in \(strip), offsets \(positions)")
            }
            print("\(name) glass edge at \(edge) px, variation \(high - low) px over \(width) columns")
        }
    }
}
