import SwiftUI

/// The Helium logo, from resources/branding/product_logo.icon.
struct HeliumMark: Shape {
    private static let points: [(CGFloat, CGFloat)] = [
        (33.19, 51.17), (28, 55), (22.81, 51.17), (25.17, 32.9), (10.5, 44.08), (4.59, 41.5),
        (5.31, 35.09), (22.33, 28), (5.31, 20.91), (4.59, 14.5), (10.5, 11.92), (25.17, 23.1),
        (22.81, 4.83), (28, 1), (33.19, 4.83), (30.83, 23.1), (45.5, 11.92), (51.41, 14.5),
        (50.69, 20.91), (33.67, 28), (50.69, 35.09), (51.41, 41.5), (45.5, 44.08), (30.83, 32.9)
    ]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 56
        let origin = CGPoint(x: rect.midX - 28 * scale, y: rect.midY - 28 * scale)
        var path = Path()
        path.addLines(Self.points.map { CGPoint(x: origin.x + $0.0 * scale, y: origin.y + $0.1 * scale) })
        path.closeSubpath()
        return path
    }
}

/// Chromium's site information icon: two sliders set in opposite directions.
struct TuneMark: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 16
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + (x - 8) * unit, y: rect.midY + (y - 8) * unit)
        }
        var path = Path()
        let sliders: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(4, 8, 14.5, 4.5), (12, 1.5, 8, 11.5)]
        for (knob, start, end, y) in sliders {
            path.addEllipse(in: CGRect(origin: point(knob - 2, y - 2), size: CGSize(width: 4 * unit, height: 4 * unit)))
            path.move(to: point(start, y))
            path.addLine(to: point(end, y))
        }
        return path
    }
}

/// The material behind the address bar and floating buttons: Liquid Glass, or the theme's solid color.
struct Surface: ViewModifier {
    let radius: CGFloat
    /// Material marks its most important button with a color of its own.
    var strong = false
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        if theme.kind == .glass {
            if #available(iOS 26.0, *) {
                // Not interactive: such glass also takes touches meant for a menu that is open above it.
                content.glassEffect(.regular, in: shape)
            } else {
                content.background(.regularMaterial, in: shape)
                    .overlay { shape.strokeBorder(theme.outline, lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
            }
        } else {
            content.background {
                    shape.fill(strong ? theme.container(0).fill : theme.field)
                        .shadow(color: .black.opacity(theme.kind == .material ? 0.2 : 0), radius: 6, y: 3)
                }
                .overlay { if theme.kind == .nothing { shape.strokeBorder(theme.outline, lineWidth: 1) } }
        }
    }
}

/// Lets neighboring glass shapes blend and morph, and keeps them in one rendering pass.
struct SurfaceGroup<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        if #available(iOS 26.0, *), theme.kind == .glass {
            GlassEffectContainer(spacing: 6) { content }
        } else {
            content
        }
    }
}

/// An icon in the bar. It gets its own surface when the bar floats.
struct BarIcon: ViewModifier {
    var surface = true
    var strong = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let icon = content.labelStyle(.iconOnly).font(.system(size: 18, weight: .medium))
            .foregroundStyle(strong && theme.kind == .material ? theme.container(0).text : theme.text).opacity(enabled ? 1 : 0.35)
            .frame(width: max(theme.control, 44), height: theme.control).contentShape(Rectangle())
        if surface && !theme.docked { icon.modifier(Surface(radius: theme.control / 2, strong: strong && theme.kind == .material)) } else { icon }
    }
}

/// Draws a button's label as a bar or field icon, so that the whole icon area can be tapped.
struct IconStyle<Icon: ViewModifier>: ButtonStyle {
    let icon: Icon
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(icon).opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Dims a pressed button and lets it give a little.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Colors for lists and forms shown in sheets.
struct SheetStyle: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden).background(theme.sheet).tint(theme.accent)
            .foregroundStyle(theme.text).environment(\.font, theme.font(.body))
    }
}

/// A site icon. Without one, small icons show a globe and large ones the site's initial.
struct SiteIcon: View {
    let image: UIImage?
    let url: String
    var size: CGFloat = 16
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: size / 8))
            } else if url.isEmpty {
                HeliumMark().fill(theme.secondary)
            } else if size < 24 {
                Image(systemName: "globe").font(.system(size: size * 0.9)).foregroundStyle(theme.secondary)
            } else {
                Text(initial).foregroundStyle(theme.secondary)
                    .font(theme.kind == .nothing ? .custom("Doto-Black", fixedSize: size) : .system(size: size * 0.7, weight: .semibold))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }

    private var initial: String {
        (Address(url)?.host.first).map { String($0).uppercased() } ?? "?"
    }
}

/// An address split the way Helium shows it: no scheme, no "www.", and a separate path.
struct Address {
    let host: String
    let path: String

    init?(_ text: String) {
        guard let parts = URLComponents(string: text), var host = parts.host, !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if let port = parts.port { host += ":\(port)" }
        var path = parts.percentEncodedPath == "/" ? "" : parts.percentEncodedPath
        if let query = parts.percentEncodedQuery { path += "?" + query }
        if let fragment = parts.percentEncodedFragment { path += "#" + fragment }
        self.host = host
        self.path = path
    }
}
