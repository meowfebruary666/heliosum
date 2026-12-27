import SwiftUI

/// The color Material 3 builds its whole scheme from. iOS does not share the wallpaper's colors, so it is chosen in Settings.
enum Tint: String, CaseIterable, Identifiable {
    case purple, blue, teal, green, yellow, orange, pink
    static let storage = "tint"
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    static var current: Tint { UserDefaults.standard.string(forKey: storage).flatMap(Tint.init) ?? .purple }

    /// Made with Google's material-color-utilities (tonal spot scheme). In order: surface, surface container high and low,
    /// outline variant, on surface, on surface variant, primary, on primary, then the primary, secondary and
    /// tertiary containers, each followed by the color on top of it.
    private var tones: (light: [UInt32], dark: [UInt32]) {
        switch self {
        case .purple:
            return (light: [0xFDF7FF, 0xECE6EE, 0xF8F2FA, 0xCAC4CF, 0x1D1B20, 0x49454E, 0x65558F,
                 0xFFFFFF, 0xE9DDFF, 0x4D3D75, 0xE8DEF8, 0x4A4458, 0xFFD9E3, 0x633B48],
                    dark: [0x141218, 0x2B292F, 0x1D1B20, 0x49454E, 0xE6E0E9, 0xCAC4CF, 0xCFBDFE,
                 0x36275D, 0x4D3D75, 0xE9DDFF, 0x4A4458, 0xE8DEF8, 0x633B48, 0xFFD9E3])
        case .blue:
            return (light: [0xFAF8FF, 0xE8E7EF, 0xF4F3FA, 0xC5C6D0, 0x1A1B21, 0x45464F, 0x495D92,
                 0xFFFFFF, 0xDAE2FF, 0x304578, 0xDCE2F9, 0x404659, 0xFED7F9, 0x5A3D59],
                    dark: [0x121318, 0x282A2F, 0x1A1B21, 0x45464F, 0xE2E2E9, 0xC5C6D0, 0xB2C5FF,
                 0x172E60, 0x304578, 0xDAE2FF, 0x404659, 0xDCE2F9, 0x5A3D59, 0xFED7F9])
        case .teal:
            return (light: [0xF4FBFA, 0xE3E9E9, 0xEFF5F5, 0xBEC8C9, 0x161D1D, 0x3F4949, 0x00696D,
                 0xFFFFFF, 0x9CF1F5, 0x004F52, 0xCCE8E9, 0x324B4C, 0xD5E3FF, 0x364764],
                    dark: [0x0E1415, 0x252B2B, 0x161D1D, 0x3F4949, 0xDDE4E4, 0xBEC8C9, 0x80D4D8,
                 0x003739, 0x004F52, 0x9CF1F5, 0x324B4C, 0xCCE8E9, 0x364764, 0xD5E3FF])
        case .green:
            return (light: [0xF7FBF1, 0xE6E9E0, 0xF2F5EB, 0xC2C8BC, 0x191D17, 0x42493F, 0x3E6837,
                 0xFFFFFF, 0xBFF0B1, 0x265022, 0xD6E8CD, 0x3C4B37, 0xBCEBEF, 0x1E4D51],
                    dark: [0x11140F, 0x272B25, 0x191D17, 0x42493F, 0xE0E4DA, 0xC2C8BC, 0xA3D397,
                 0x0E380D, 0x265022, 0xBFF0B1, 0x3C4B37, 0xD6E8CD, 0x1E4D51, 0xBCEBEF])
        case .yellow:
            return (light: [0xFFF8F1, 0xF0E7D9, 0xFCF2E5, 0xD0C5B4, 0x1F1B13, 0x4D4639, 0x765B0B,
                 0xFFFFFF, 0xFFDF97, 0x5A4300, 0xF3E1BB, 0x51452A, 0xCAEBC6, 0x324D32],
                    dark: [0x17130B, 0x2E2921, 0x1F1B13, 0x4D4639, 0xEAE1D4, 0xD0C5B4, 0xE6C26C,
                 0x3E2E00, 0x5A4300, 0xFFDF97, 0x51452A, 0xF3E1BB, 0x324D32, 0xCAEBC6])
        case .orange:
            return (light: [0xFFF8F6, 0xF6E5DE, 0xFFF1EB, 0xD7C2BA, 0x221A16, 0x52443D, 0x8D4D2D,
                 0xFFFFFF, 0xFFDBCC, 0x703718, 0xFFDBCC, 0x5C4033, 0xEDE4A9, 0x4D471C],
                    dark: [0x1A120E, 0x322824, 0x221A16, 0x52443D, 0xF0DFD8, 0xD7C2BA, 0xFFB694,
                 0x542104, 0x703718, 0xFFDBCC, 0x5C4033, 0xFFDBCC, 0x4D471C, 0xEDE4A9])
        case .pink:
            return (light: [0xFFF8F8, 0xF4E4E8, 0xFFF0F3, 0xD4C2C7, 0x21191C, 0x504348, 0x894A67,
                 0xFFFFFF, 0xFFD8E6, 0x6E334F, 0xFED9E6, 0x593F4A, 0xFFDCC6, 0x633E23],
                    dark: [0x191114, 0x30282B, 0x21191C, 0x504348, 0xEEDFE2, 0xD4C2C7, 0xFFB0D0,
                 0x531D38, 0x6E334F, 0xFFD8E6, 0x593F4A, 0xFED9E6, 0x633E23, 0xFFDCC6])
        }
    }

    /// Made once, because two colors that look the same are not equal.
    private static let themes = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.scheme) })
    var theme: Theme { Self.themes[self] ?? scheme }

    private var scheme: Theme {
        let (light, dark) = tones
        func tone(_ index: Int, alpha: CGFloat = 1) -> Color { Theme.color(light[index], dark[index], alpha: alpha) }
        return Theme(
            kind: .material,
            bar: tone(0), field: tone(1), page: tone(0), tile: tone(10), sheet: tone(2), row: tone(1),
            outline: tone(3), highlight: tone(4, alpha: 0.1), text: tone(4), secondary: tone(5),
            accent: tone(6), onAccent: tone(7), error: Theme.color(0xBA1A1A, 0xFFB4AB),
            docked: false, control: 52, radius: 26, tileRadius: 16, cardRadius: 28, family: "GoogleSansFlex",
            containers: [Theme.Container(fill: tone(8), text: tone(9)), Theme.Container(fill: tone(10), text: tone(11)),
                         Theme.Container(fill: tone(12), text: tone(13))])
    }
}

/// One of Material's scalloped shapes.
struct Cookie: Shape {
    var lobes = 9
    var depth = 0.07
    var turn = 0.0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(depth, turn) }
        set {
            depth = newValue.first
            turn = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        Motion.cookie(CGPoint(x: rect.midX, y: rect.midY), min(rect.width, rect.height) / 2 / (1 + depth),
                      lobes: (lobes, lobes), depth: depth, turn: turn)
    }

    /// The shapes shortcuts take turns with.
    static func shortcut(_ index: Int) -> Cookie {
        switch index % 4 {
        case 0: Cookie(lobes: 9)
        case 1: Cookie(lobes: 4, depth: 0.1, turn: .pi / 4)
        case 2: Cookie(lobes: 1, depth: 0)
        default: Cookie(lobes: 8, depth: 0.1)
        }
    }
}

/// Material's loading indicator, which turns while it changes from one shape into the next.
struct ShapeLoader: View {
    let color: Color
    var size: CGFloat = 38
    private static let lobes = [4, 9, 5, 12, 7, 8]

    var body: some View {
        TimelineView(.animation) { now in
            Canvas { context, area in
                let time = now.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 650 * 0.65) / 0.65
                let step = Int(time)
                let part = time - Double(step)
                // Each change overshoots a little.
                let blend = 1 - exp(-7 * part) * cos(9 * part)
                let shape = Motion.cookie(CGPoint(x: area.width / 2, y: area.height / 2), Double(area.width) * 0.43,
                                          lobes: (Self.lobes[step % 6], Self.lobes[(step + 1) % 6]), blend: blend, depth: 0.12,
                                          turn: Double(step % 40) * .pi / 2 + blend * .pi / 2 + time * 0.2)
                context.fill(shape, with: .color(color))
            }
        }.frame(width: size, height: size)
    }
}

/// The time in a scalloped shape, with the date below it.
struct CookieClock: View {
    @Environment(\.theme) private var theme
    @State private var turn = 0.0

    var body: some View {
        let container = theme.container(0)
        TimelineView(.everyMinute) { now in
            VStack(spacing: 14) {
                Text(now.date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                    .font(.custom("GoogleSansFlex-Medium", size: 46, relativeTo: .largeTitle)).monospacedDigit()
                    .foregroundStyle(container.text).frame(width: 168, height: 168)
                    .background { Cookie(lobes: 12, depth: 0.05, turn: turn).fill(container.fill) }
                Text(now.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(theme.font(.title3, .medium)).foregroundStyle(theme.text)
            }.accessibilityElement(children: .combine)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .onAppear {
            guard Motion.on else { return }
            withAnimation(.spring(response: 1.1, dampingFraction: 0.6)) { turn = .pi / 2 }
        }
    }
}
