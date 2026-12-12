import SwiftUI
#if os(macOS)
import AppKit
import Combine
#endif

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

/// Raw values also serve as the existing AppStorage values.
enum MailAppearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Set the preference on each presentation, including an already open sheet.
    func mailAppearance(_ appearance: MailAppearance) -> some View {
        #if os(macOS)
        modifier(MacMailAppearance(appearance: appearance))
        #else
        preferredColorScheme(appearance.colorScheme)
        #endif
    }
}

#if os(macOS)
private extension NSAppearance {
    var mailColorScheme: ColorScheme {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }
}

private struct MacMailAppearance: ViewModifier {
    let appearance: MailAppearance
    // Clearing a window override can leave SwiftUI on its previous scheme.
    // Follow the application's appearance, independent of this window's override.
    @State private var systemScheme = NSApplication.shared.effectiveAppearance.mailColorScheme

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(appearance.colorScheme ?? systemScheme)
            .onReceive(NSApplication.shared.publisher(for: \.effectiveAppearance)) { value in
                systemScheme = value.mailColorScheme
            }
    }
}
#endif

/// A sheet can change appearance independently of the window presenting it.
/// Resolve the background where it is drawn, alongside its semantic labels.
enum MailSurface: ShapeStyle {
    case canvas, chrome

    func resolve(in environment: EnvironmentValues) -> Color {
        color(for: environment.colorScheme)
    }

    func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .canvas:
            scheme == .dark ? Color(white: 0.085) : Color(red: 0.969, green: 0.969, blue: 0.953)
        case .chrome:
            scheme == .dark ? Color(white: 0.14) : .white
        }
    }
}

enum MailStyle {
    static let accent = Color(red: 0.91, green: 0.32, blue: 0.10)
    static let confirmation = Color(red: 0.76, green: 0.25, blue: 0.075)
    #if os(macOS)
    static let actionSize: CGFloat = 36
    #else
    static let actionSize: CGFloat = 44
    #endif
}

/// Size the label itself. A frame outside a Button can leave a glyph-sized hit area.
struct MailActionIcon: View {
    let symbol: String
    var size: CGFloat = MailStyle.actionSize
    @Environment(\.colorScheme) private var colorScheme
    #if os(macOS)
    @State private var hovering = false
    #endif

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size >= 44 ? 19 : 17, weight: .medium))
            .foregroundStyle(colorScheme == .dark ? Color(white: 0.94) : Color(white: 0.16))
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            #if os(macOS)
            .background(Color.primary.opacity(hovering ? 0.09 : 0), in: Circle())
            .onHover { hovering = $0 }
            #endif
    }
}

/// Let previews and isolated tests exercise the same opaque controls without
/// changing accessibility settings on the host.
extension EnvironmentValues {
    @Entry var mailOpaqueControls = false
}

struct MailTransparency: DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.mailOpaqueControls) private var opaqueControls
    var isReduced: Bool { reduce || opaqueControls }
}

/// Keep the content matte. Only navigation controls and the composer use glass.
struct MailGlass: ViewModifier {
    private var transparency = MailTransparency()
    let radius: CGFloat

    init(radius: CGFloat) {
        self.radius = radius
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !transparency.isReduced {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(MailSurface.chrome, in: shape)
                .overlay { shape.strokeBorder(.primary.opacity(0.14)).allowsHitTesting(false) }
        }
        #else
        content.background(MailSurface.chrome, in: shape)
        #endif
    }
}

struct MailComposerSurface: ViewModifier {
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
            .background {
                Color.clear
                    .modifier(MailGlass(radius: height / 2))
                    .allowsHitTesting(false)
            }
    }
}

/// A native glass button for standalone text actions.
struct MailGlassButton: ViewModifier {
    private var transparency = MailTransparency()

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !transparency.isReduced {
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
            .background(MailSurface.chrome, in: Capsule())
    }
}

/// Embedded actions and opaque fallbacks keep the parent surface still.
/// The Button owns cancellation. Reduce Motion keeps the contrast cue.
private struct MailPressFeedback: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let pressed = enabled && isPressed
        return content
            .opacity(enabled ? (pressed ? 0.78 : 1) : 0.44)
            .scaleEffect(pressed && !reduceMotion ? 1.1 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.22), value: pressed)
    }
}

struct MailInlineActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0), in: Capsule())
            .modifier(MailPressFeedback(isPressed: configuration.isPressed))
    }
}

/// The colored send surface is inset from the edges of its touch target.
struct MailSendStyle: ButtonStyle {
    private var transparency = MailTransparency()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let diameter = max(32, MailStyle.actionSize - 8)
        let label = configuration.label.frame(width: diameter, height: diameter)
        return Group {
            #if compiler(>=6.2)
            if #available(iOS 26, macOS 26, *), enabled, !transparency.isReduced, !reduceMotion {
                label.glassEffect(.regular.tint(MailStyle.confirmation).interactive(), in: Circle())
            } else {
                solid(label, pressed: configuration.isPressed)
            }
            #else
            solid(label, pressed: configuration.isPressed)
            #endif
        }
        .frame(width: MailStyle.actionSize, height: MailStyle.actionSize)
        .contentShape(Rectangle())
    }

    private func solid(_ label: some View, pressed: Bool) -> some View {
        label.background(MailStyle.confirmation, in: Circle())
            .modifier(MailPressFeedback(isPressed: pressed))
    }
}

#if compiler(>=6.2)
@available(iOS 26, macOS 26, *)
private struct MailInteractiveGlass: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? 1 : 0.44)
            .background(Color.primary.opacity(reduceMotion && enabled && configuration.isPressed ? 0.14 : 0),
                        in: Circle())
            .glassEffect(.regular.interactive(enabled && !reduceMotion), in: Circle())
    }
}
#endif

/// Share the outline of grouped actions while keeping the interaction on
/// each Button or Menu. Search fields and text inputs use passive glass.
struct MailGlassActions: ViewModifier {
    let grouped: Bool
    private var transparency = MailTransparency()

    init(grouped: Bool = false) {
        self.grouped = grouped
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, macOS 26, *), !transparency.isReduced {
            if grouped {
                // Match the ends to the individual circles. Blending two circles
                // alone leaves a dip between them even when both are at rest.
                GlassEffectContainer(spacing: 0) {
                    content.buttonStyle(MailInteractiveGlass())
                        .background {
                            Color.clear
                                .glassEffect(.regular, in: Capsule(style: .circular))
                                .allowsHitTesting(false)
                        }
                }
            } else {
                content.buttonStyle(MailInteractiveGlass())
            }
        } else {
            opaqueControls(content)
        }
        #else
        opaqueControls(content)
        #endif
    }

    private func opaqueControls(_ content: Content) -> some View {
        content.buttonStyle(MailInlineActionStyle())
            .modifier(MailGlass(radius: MailStyle.actionSize / 2))
    }
}

#if os(iOS)
/// A single navigation surface for adjacent actions. Keep each child a full
/// touch target even when a system bar compresses its individual items.
struct MailToolbarGroup<Actions: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    var grouped = false
    @ViewBuilder let actions: () -> Actions

    var body: some ToolbarContent {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            ToolbarItem(placement: placement) { controls }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { controls }
        }
        #else
        ToolbarItem(placement: placement) { controls }
        #endif
    }

    private var controls: some View {
        HStack(spacing: 0, content: actions)
            .menuStyle(.button)
            .fixedSize()
            .accessibilityElement(children: .contain)
            .modifier(MailGlassActions(grouped: grouped))
    }
}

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
