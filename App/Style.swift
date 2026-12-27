import SwiftUI

/// Helium's default (grayscale) theme, resolved from its color mixers.
/// See patches/helium/ui/helium-color-scheme.patch and helium_chrome_color_mixer.cc.
enum Palette {
    /// Tab strip, toolbar and the frame around the page.
    static let frame = color(0xFFFFFF, 0x1E2020)
    /// Address bar and active tab.
    static let field = color(0xE8E8E8, 0x3A3C3C, alpha: 0.8)
    /// Address bar suggestions.
    static let popup = color(0xFFFFFF, 0x3A3C3C)
    /// New tab page.
    static let page = color(0xFFFFFF, 0x272929)
    static let tile = color(0xE8E8E8, 0x434659)
    static let outline = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? rgb(0xFDFCFC, 0.1) : rgb(0xE8E8E8, 1)
    })
    static let divider = color(0xE8E8E8, 0x5D5E5F)
    static let highlight = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? rgb(0xFDFCFC, 0.1) : rgb(0x1A1C1C, 0.06)
    })
    static let text = color(0x1A1C1C, 0xE3E2E2)
    static let secondary = color(0x464747, 0xC6C6C6)
    static let accent = color(0x3551D2, 0xBAC3FF)
    static let error = color(0xBA1A1A, 0xFFB4AB)

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    private static func color(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { rgb($0.userInterfaceStyle == .dark ? dark : light, alpha) })
    }
}

/// Helium's layout constants, using its touch sizes where it defines them.
enum Metrics {
    static let padding: CGFloat = 4
    static let bar: CGFloat = 36
    static let icon: CGFloat = 18
    static let radius: CGFloat = 8
    static let popupRadius: CGFloat = 12
    static let frameInset: CGFloat = 3
    static let tabWidth: CGFloat = 190
    static let minimumTabWidth: CGFloat = 108
}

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

/// A flat square toolbar button with Helium's 8 pt pressed highlight.
struct BarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.barIcon()
            .opacity(enabled ? 1 : 0.38)
            .background(configuration.isPressed ? Palette.highlight : .clear,
                        in: RoundedRectangle(cornerRadius: Metrics.radius))
    }
}

extension View {
    func barIcon() -> some View {
        labelStyle(.iconOnly).font(.system(size: Metrics.icon - 1, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .frame(width: Metrics.bar, height: Metrics.bar).contentShape(Rectangle())
    }

    /// Cuts long text off with a fade instead of an ellipsis, like tab titles in Helium.
    func fadingTail() -> some View {
        lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                }
            }
    }

    /// Colors for lists and forms shown in sheets.
    func heliumSheet() -> some View {
        scrollContentBackground(.hidden).background(Palette.frame).tint(Palette.accent)
    }
}

/// A site icon. Without one, small icons show a globe and new tab page tiles the site's initial.
struct SiteIcon: View {
    let image: UIImage?
    let url: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: size / 8))
            } else if url.isEmpty {
                HeliumMark().fill(Palette.secondary)
            } else if size < 24 {
                Image(systemName: "globe").font(.system(size: size * 0.9)).foregroundStyle(Palette.secondary)
            } else {
                Text(initial).font(.system(size: size * 0.7, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }

    private var initial: String {
        (Address(url)?.host.first).map { String($0).uppercased() } ?? "?"
    }
}

/// An address split the way Helium shows it: no scheme, no "www.", and a dimmed path.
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
