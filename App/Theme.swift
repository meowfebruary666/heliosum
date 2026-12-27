import CoreText
import SwiftUI

/// Everything that differs between the app's looks. Views read it from the environment.
struct Theme: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case helium, glass, nothing, material
        var id: String { rawValue }
        var name: String {
            switch self {
            case .helium: "Helium"
            case .glass: "Liquid Glass"
            case .nothing: "Nothing"
            case .material: "Material 3"
            }
        }
    }

    let kind: Kind
    /// Behind a docked bar and the status bar.
    let bar: Color
    /// Address bar and buttons.
    let field: Color
    let page: Color
    let tile: Color
    let sheet: Color
    let row: Color
    let outline: Color
    let highlight: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let onAccent: Color
    let error: Color
    /// Docked bars span the screen. The others float over the page.
    let docked: Bool
    /// Height of the address bar and its buttons.
    let control: CGFloat
    let radius: CGFloat
    let tileRadius: CGFloat
    let cardRadius: CGFloat
    var family: String?

    /// Space the bar takes from the page, above the home indicator.
    var inset: CGFloat { control + (docked ? 12 : 6) }

    static let storage = "theme"

    /// The chosen theme, for code outside of views.
    static var current: Theme {
        .of(UserDefaults.standard.string(forKey: storage).flatMap(Kind.init) ?? .helium)
    }

    /// Gives a system navigation bar the theme's colors and font.
    @MainActor func apply(to bar: UINavigationController) {
        guard kind != .glass else { return }
        let look = UINavigationBarAppearance()
        look.configureWithOpaqueBackground()
        look.backgroundColor = UIColor(sheet)
        look.shadowColor = UIColor(outline)
        let font = family.flatMap { UIFont(name: "\($0)-SemiBold", size: 17) } ?? .systemFont(ofSize: 17, weight: .semibold)
        look.titleTextAttributes = [.font: font, .foregroundColor: UIColor(text)]
        bar.navigationBar.standardAppearance = look
        bar.navigationBar.scrollEdgeAppearance = look
        bar.navigationBar.tintColor = UIColor(accent)
    }

    static func of(_ kind: Kind) -> Theme {
        switch kind {
        case .helium: helium
        case .glass: glass
        case .nothing: nothing
        case .material: material
        }
    }

    // MARK: Looks

    /// Helium's default (grayscale) theme, resolved from its color mixers.
    /// See patches/helium/ui/helium-color-scheme.patch and helium_chrome_color_mixer.cc.
    static let helium = Theme(
        kind: .helium,
        bar: color(0xFFFFFF, 0x1E2020), field: color(0xEDEDED, 0x343636),
        page: color(0xFFFFFF, 0x272929), tile: color(0xE8E8E8, 0x434659),
        sheet: color(0xFFFFFF, 0x1E2020), row: color(0xEDEDED, 0x343636),
        outline: color(0xE8E8E8, 0x3A3C3C), highlight: color(0x1A1C1C, 0xFDFCFC, alpha: 0.08),
        text: color(0x1A1C1C, 0xE3E2E2), secondary: color(0x464747, 0xC6C6C6),
        accent: color(0x3551D2, 0xBAC3FF), onAccent: color(0xFFFFFF, 0x1A1C1C), error: color(0xBA1A1A, 0xFFB4AB),
        docked: true, control: 44, radius: 10, tileRadius: 8, cardRadius: 10)

    /// Apple's own colors. The surfaces are real Liquid Glass on iOS 26 and later.
    static let glass = Theme(
        kind: .glass,
        bar: Color(uiColor: .systemBackground), field: Color(uiColor: .secondarySystemBackground),
        page: Color(uiColor: .systemGroupedBackground), tile: Color(uiColor: .secondarySystemGroupedBackground),
        sheet: Color(uiColor: .systemGroupedBackground), row: Color(uiColor: .secondarySystemGroupedBackground),
        outline: Color(uiColor: .separator), highlight: Color(uiColor: .quaternarySystemFill),
        text: Color(uiColor: .label), secondary: Color(uiColor: .secondaryLabel),
        accent: Color(uiColor: .systemBlue), onAccent: .white, error: Color(uiColor: .systemRed),
        docked: false, control: 48, radius: 24, tileRadius: 15, cardRadius: 18)

    /// Black, white and grays from Nothing's brand palette, with the red of its widgets as the only accent.
    static let nothing = Theme(
        kind: .nothing,
        bar: color(0xFFFFFF, 0x000000), field: color(0xFFFFFF, 0x111111),
        page: color(0xFFFFFF, 0x000000), tile: color(0xF1EFED, 0x1B1B1B),
        sheet: color(0xFFFFFF, 0x000000), row: color(0xF1EFED, 0x1B1B1B),
        outline: color(0xDCD7D2, 0x3A3A3A), highlight: color(0x000000, 0xFFFFFF, alpha: 0.1),
        text: color(0x000000, 0xFFFFFF), secondary: color(0x585A5A, 0xB1B3B3),
        accent: color(0xD71920, 0xD71920), onAccent: .white, error: color(0xD71920, 0xFF5A5F),
        docked: false, control: 48, radius: 24, tileRadius: 23, cardRadius: 20, family: "Geist")

    /// The Material 3 baseline scheme, from the tokens published with material-web.
    static let material = Theme(
        kind: .material,
        bar: color(0xF3EDF7, 0x211F26), field: color(0xE6E0E9, 0x36343B),
        page: color(0xFEF7FF, 0x141218), tile: color(0xE8DEF8, 0x4A4458),
        sheet: color(0xF7F2FA, 0x1D1B20), row: color(0xECE6F0, 0x2B2930),
        outline: color(0xCAC4D0, 0x49454F), highlight: color(0x1D1B20, 0xE6E0E9, alpha: 0.1),
        text: color(0x1D1B20, 0xE6E0E9), secondary: color(0x49454F, 0xCAC4D0),
        accent: color(0x6750A4, 0xD0BCFF), onAccent: color(0xFFFFFF, 0x381E72), error: color(0xB3261E, 0xF2B8B5),
        docked: true, control: 56, radius: 28, tileRadius: 16, cardRadius: 28, family: "GoogleSansFlex")

    private static func color(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor {
            let hex = $0.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        })
    }

    // MARK: Type

    private static let sizes: [Font.TextStyle: CGFloat] = [
        .largeTitle: 34, .title: 28, .title2: 22, .title3: 20, .headline: 17, .body: 17,
        .callout: 16, .subheadline: 15, .footnote: 13, .caption: 12, .caption2: 11
    ]

    func font(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        guard let family else { return Font.system(style).weight(weight) }
        let face = weight == .regular ? "Regular" : weight == .medium ? "Medium" : "SemiBold"
        return .custom("\(family)-\(face)", size: Self.sizes[style] ?? 17, relativeTo: style)
    }

    /// Short labels. Nothing sets these in a monospaced face.
    func label(_ style: Font.TextStyle) -> Font {
        kind == .nothing ? .custom("GeistMono-Medium", size: (Self.sizes[style] ?? 17) - 1, relativeTo: style) : font(style, .medium)
    }

    /// Registers the bundled fonts, which are only used by the themes that name them.
    static func registerFonts() {
        let files = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        CTFontManagerRegisterFontURLs(files as CFArray, .process, true, nil)
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme.helium
}
