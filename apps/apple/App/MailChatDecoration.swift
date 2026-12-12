import SwiftUI

struct MailBotBadge: View {
    let names: [String]
    let size: CGFloat

    var body: some View {
        ZStack {
            if names.count > 1 {
                face(for: names[0], diameter: size * 0.70)
                    .offset(x: -size * 0.12, y: -size * 0.10)
                face(for: names[1], diameter: size * 0.70)
                    .offset(x: size * 0.12, y: size * 0.10)
            } else {
                face(for: names.first ?? "Bot", diameter: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func face(for name: String, diameter: CGFloat) -> some View {
        let initial = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().unicodeScalars.first
        let isSage = (initial?.value ?? 0).isMultiple(of: 2)
        let backdrop = isSage
            ? Color(red: 0.80, green: 0.87, blue: 0.78)
            : Color(red: 0.89, green: 0.84, blue: 0.93)
        let sprout = isSage
            ? Color(red: 0.38, green: 0.51, blue: 0.36)
            : Color(red: 0.57, green: 0.44, blue: 0.63)
        let ink = Color(red: 0.27, green: 0.23, blue: 0.25)

        return Canvas { context, size in
            let d = size.width
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * d, y: y * d) }
            func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x * d, y: y * d, width: w * d, height: h * d))
            }
            context.fill(ellipse(0, 0, 1, 1), with: .color(backdrop))
            context.fill(ellipse(0.18, 0.31, 0.64, 0.57), with: .color(.black.opacity(0.11)))
            context.fill(ellipse(0.17, 0.28, 0.66, 0.57),
                         with: .color(Color(red: 1.0, green: 0.98, blue: 0.92)))

            var leaf = Path()
            leaf.move(to: point(0.51, 0.31))
            leaf.addQuadCurve(to: point(0.28, 0.15), control: point(0.32, 0.33))
            leaf.addQuadCurve(to: point(0.49, 0.24), control: point(0.46, 0.13))
            leaf.addQuadCurve(to: point(0.72, 0.13), control: point(0.54, 0.12))
            leaf.addQuadCurve(to: point(0.51, 0.31), control: point(0.68, 0.29))
            leaf.closeSubpath()
            context.fill(leaf, with: .color(sprout))

            let blush = Color(red: 0.95, green: 0.65, blue: 0.59).opacity(0.70)
            context.fill(ellipse(0.25, 0.59, 0.14, 0.085), with: .color(blush))
            context.fill(ellipse(0.61, 0.59, 0.14, 0.085), with: .color(blush))
            context.fill(ellipse(0.35, 0.47, 0.075, 0.10), with: .color(ink))
            context.fill(ellipse(0.575, 0.47, 0.075, 0.10), with: .color(ink))
            var smile = Path()
            smile.move(to: point(0.441, 0.60))
            smile.addQuadCurve(to: point(0.559, 0.60), control: point(0.50, 0.713))
            context.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: d * 0.045, lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

enum MailStyle {
    static let accent = Color(red: 0.91, green: 0.32, blue: 0.10)
    static let confirmation = Color(red: 0.76, green: 0.25, blue: 0.075)
}

/// Keep the content matte. Only navigation controls and the composer use glass.
struct MailGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let radius: CGFloat
    let fallback: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(fallback, in: shape)
        }
        #else
        content.background(fallback, in: shape)
        #endif
    }
}

struct MailComposerSurface: ViewModifier {
    let fallback: Color

    func body(content: Content) -> some View {
        #if os(macOS)
        let height: CGFloat = 46
        let trailing: CGFloat = 6
        #else
        let height: CGFloat = 48
        let trailing: CGFloat = 4
        #endif
        return content
            .padding(.leading, 6)
            .padding(.trailing, trailing)
            .padding(.vertical, 2)
            .frame(minHeight: height)
            .modifier(MailGlass(radius: height / 2, fallback: fallback))
    }
}

/// Standalone buttons opt in to native glass. Toolbar items use system defaults.
struct MailGlassButton: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let fallback: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !reduceTransparency {
            content.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            fallbackButton(content)
        }
        #else
        fallbackButton(content)
        #endif
    }

    private func fallbackButton(_ content: Content) -> some View {
        content.buttonStyle(.bordered)
            .background(fallback, in: Capsule())
    }
}

#if os(iOS)
/// The design uses the unread mark as the only trailing indicator on chat rows.
struct MailDisclosureVisibility: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.navigationLinkIndicatorVisibility(.hidden)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
#endif

#if os(macOS)
/// Chrome glass is visual only. Native buttons and menus remain in the foreground
/// so pointer events do not depend on the glass effect's own interaction layer.
struct MacChromeBackground: ViewModifier {
    let radius: CGFloat
    let fallback: Color

    func body(content: Content) -> some View {
        content.background {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(MailGlass(radius: radius, fallback: fallback))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct MacChromeTarget: ViewModifier {
    var selected = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                Capsule()
                    .fill(Color.primary.opacity(selected ? (hovering ? 0.20 : 0.14) : (hovering ? 0.11 : 0)))
                    .padding(3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onHover { hovering = $0 }
    }
}

struct MacChromePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Capsule()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0))
                    .padding(3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}
#endif
