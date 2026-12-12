import AppKit
import CoreImage
import SwiftUI

extension MacOffscreen {
    private struct SettingsHost: View {
        let demo: DemoSession
        @AppStorage("botmails.appearance") private var appearance = MailAppearance.system
        @State private var replyAlerts = true

        var body: some View {
            MacSettingsSheet(appearance: $appearance, replyAlerts: $replyAlerts, demo: demo,
                             viewport: CGSize(width: 1236, height: 704))
        }
    }

    func checkSettingsAppearance() async throws {
        // Simulate both system appearances in this unshown process only.
        let app = NSApplication.shared
        let original = app.appearance
        defer {
            app.appearance = original
            preferences.removeObject(forKey: "botmails.appearance")
        }
        app.appearance = NSAppearance(named: .aqua)
        let workspace = NSHostingView(rootView: ConversationsView(demo: demo).defaultAppStorage(preferences))
        let mainWindow = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1236, height: 704),
                                  styleMask: .borderless, backing: .buffered, defer: false)
        mainWindow.contentView = workspace
        defer { mainWindow.contentView = nil }
        let root = SettingsHost(demo: demo)
            .environment(\.accessibilityEnabled, true)
            .defaultAppStorage(preferences)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        let context = CIContext()

        func segmentedControl(in view: NSView) -> NSSegmentedControl? {
            if let picker = view as? NSSegmentedControl { return picker }
            for child in view.subviews {
                if let picker = segmentedControl(in: child) { return picker }
            }
            return nil
        }

        func choose(_ option: MailAppearance) throws {
            guard !window.isVisible, !window.isKeyWindow,
                  let picker = segmentedControl(in: view), picker.window === window,
                  let action = picker.action, let target = picker.target,
                  picker.segmentCount == MailAppearance.allCases.count,
                  let index = MailAppearance.allCases.firstIndex(of: option) else {
                throw Failure("Missing appearance picker in the unshown settings view")
            }
            // Use the actual control's action without posting a desktop event.
            picker.selectedSegment = index
            guard picker.sendAction(action, to: target) else {
                throw Failure("Could not select \(option.rawValue) in Settings")
            }
        }

        func verify(_ name: String, choice: MailAppearance = .system, expected: NSAppearance.Name) async throws {
            try await Task.sleep(for: .milliseconds(300))
            view.layoutSubtreeIfNeeded()
            let saved = preferences.string(forKey: "botmails.appearance") ?? "System"
            guard saved == choice.rawValue,
                  segmentedControl(in: view)?.selectedSegment == MailAppearance.allCases.firstIndex(of: choice),
                  [mainWindow, window].allSatisfy({
                      !$0.isVisible && !$0.isKeyWindow &&
                          $0.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected
                  }),
                  view.bounds.size == CGSize(width: 760, height: 530),
                  let close = find("mac-settings-close", in: view)?.accessibilityFrame?(),
                  min(close.width, close.height) >= 36 else {
                throw Failure("Unexpected settings appearance or geometry in \(name)")
            }
            try capture(name, view: view, window: window, renderLayers: true)
            try checkSettingsText(name, context: context, dark: expected == .darkAqua)
        }

        // Keep one live view throughout. Reopening would hide a stale palette.
        try await verify("Settings", expected: .aqua)
        try choose(.dark)
        try await verify("Settings-Dark", choice: .dark, expected: .darkAqua)
        try choose(.system)
        try await verify("Settings-ReturnLight", expected: .aqua)
        app.appearance = NSAppearance(named: .darkAqua)
        try await verify("Settings-SystemDark", expected: .darkAqua)
        try choose(.light)
        try await verify("Settings-Light", choice: .light, expected: .aqua)
        try choose(.system)
        try await verify("Settings-ReturnDark", expected: .darkAqua)
        app.appearance = NSAppearance(named: .aqua)
        try await verify("Settings-SystemLight", expected: .aqua)
    }

    /// Sample text and its immediate background in the 760 × 530 pt reference sheet.
    /// An accessibility element can exist even when its label is invisible.
    private func checkSettingsText(_ name: String, context: CIContext, dark: Bool) throws {
        var regions = [
            ("title", CGRect(x: 16, y: 12, width: 84, height: 30)),
            ("section", CGRect(x: 18, y: 69, width: 31, height: 18)),
            ("selection", CGRect(x: 39, y: 96, width: 75, height: 27)),
            ("sidebar", CGRect(x: 39, y: 135, width: 100, height: 27)),
            ("heading", CGRect(x: 202, y: 73, width: 95, height: 27)),
            ("appearance", CGRect(x: 215, y: 126, width: 108, height: 24)),
            ("language", CGRect(x: 215, y: 173, width: 85, height: 24)),
            ("value", CGRect(x: 665, y: 173, width: 63, height: 24))
        ]
        // A selected segment has its own tint. Check the other two labels
        // against the sheet, including when System is the only visible selection.
        let selected = preferences.string(forKey: "botmails.appearance") ?? "System"
        for (option, x) in [("System", 504), ("Light", 578), ("Dark", 652)] where option != selected {
            regions.append((option, CGRect(x: x, y: 127, width: 60, height: 22)))
        }
        try checkTextContrast(name, width: 760, regions: regions, context: context, dark: dark)
    }

    func checkTextContrast(_ name: String, width: CGFloat, regions: [(String, CGRect)],
                           context: CIContext, dark: Bool) throws {
        guard let image = CIImage(contentsOf: output.appendingPathComponent(name + ".png")),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw Failure("Missing \(name) capture") }
        let scale = image.extent.width / width
        func linear(_ channel: UInt8) -> Double {
            let c = Double(channel) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var minimum = Double.infinity
        for (label, rect) in regions {
            let area = CGRect(x: rect.minX * scale, y: image.extent.maxY - rect.maxY * scale,
                              width: rect.width * scale, height: rect.height * scale).integral
            let rowBytes = Int(area.width) * 4
            var bytes = [UInt8](repeating: 0, count: rowBytes * Int(area.height))
            context.render(image, toBitmap: &bytes, rowBytes: rowBytes, bounds: area, format: .RGBA8, colorSpace: space)
            let light = stride(from: 0, to: bytes.count, by: 4).map { i in
                0.2126 * linear(bytes[i]) + 0.7152 * linear(bytes[i + 1]) + 0.0722 * linear(bytes[i + 2])
            }.sorted()
            // Ignore isolated pixels and use the median as the local surface.
            let offset = light.count / 200
            let ink = light[dark ? light.count - 1 - offset : offset]
            let surface = light[light.count / 2]
            let contrast = dark ? (ink + 0.05) / (surface + 0.05) : (surface + 0.05) / (ink + 0.05)
            guard contrast >= 4.5 else { throw Failure("\(name) \(label) contrast \(contrast)") }
            minimum = min(minimum, contrast)
        }
        print("\(name) passed \(regions.count) text checks, minimum contrast \(String(format: "%.2f", minimum))")
    }
}
