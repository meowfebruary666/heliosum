import SwiftUI

/// Where a finger has moved the bar and the page. Everything follows the finger directly and springs into place
/// when it lets go. Only views that read a value are drawn again when it changes.
@MainActor @Observable
final class Stage {
    /// 0 shows the whole bar, 1 the small pill that is left while reading.
    var collapse: CGFloat = 0
    /// How far the page is pulled up towards the tab overview, from 0 to 1.
    var pull: CGFloat = 0
    /// How far the page is pushed sideways towards the next or previous tab, in points.
    var slide: CGFloat = 0
    /// Hides a tab that just slid in until its page has drawn itself.
    var cover: UIImage?
    /// Keeps the bar out of sight while all tabs are shown, so that it can come back.
    var away: CGFloat = 0
    @ObservationIgnored var size = CGSize.zero
    @ObservationIgnored var insets = EdgeInsets()

    /// Space between two tabs that slide past.
    static let gap: CGFloat = 16
    /// How far to read until the bar is small.
    static let reach: CGFloat = 110

    /// Whether the bar ends up small (1) or whole (0) after a finger that moved at this speed lets go.
    static func target(collapse: CGFloat, speed: CGFloat, atTop: Bool) -> CGFloat {
        if atTop || speed > 250 { return 0 }
        if speed < -80 { return 1 }
        return collapse > 0.5 ? 1 : 0
    }

    /// Where a pulled page is drawn.
    static func frame(in size: CGSize, pull: CGFloat) -> CGRect {
        let scale = scale(pull)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2 + shift(pull, size.height), width: width, height: height)
    }

    static func scale(_ pull: CGFloat) -> CGFloat { 1 - 0.34 * pull }
    static func shift(_ pull: CGFloat, _ height: CGFloat) -> CGFloat { -0.05 * height * pull }
    static func radius(pull: CGFloat, slide: CGFloat) -> CGFloat { min(max(pull * 6, abs(slide) / 40), 1) * 38 }

    /// Slides a neighboring tab in and makes it the current one.
    func turn(_ offset: Int, in browser: Browser) {
        guard Motion.on, size.width > 0, browser.neighbor(offset) != nil else {
            slide = 0
            browser.step(offset)
            return
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 1), completionCriteria: .logicallyComplete) {
            slide = -CGFloat(offset) * (size.width + Self.gap)
        } completion: { [self] in
            browser.step(offset)
            cover = browser.previews[browser.tab.id]
            slide = 0
            Task {
                try? await Task.sleep(for: .milliseconds(180))
                withAnimation(.easeOut(duration: 0.2)) { cover = nil }
            }
        }
    }
}

extension Theme {
    /// How things move. Material's values are the springs of its expressive motion scheme.
    @MainActor var move: Animation {
        guard Motion.on else { return .easeOut(duration: 0.2) }
        return switch kind {
        case .helium: .spring(response: 0.42, dampingFraction: 0.76)
        case .glass: .spring(response: 0.4, dampingFraction: 0.8)
        case .nothing: .spring(response: 0.28, dampingFraction: 0.88)
        case .material: .spring(response: 0.32, dampingFraction: 0.8)
        }
    }
}

/// The page, moved by the finger, with its neighbors next to it.
struct PageStage<Content: View>: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    let stage: Stage
    @ViewBuilder let content: Content

    var body: some View {
        MovedPage(slide: stage.slide, pull: stage.pull, browser: browser, web: web, stage: stage, content: content)
    }
}

/// SwiftUI calls this for every frame of a spring, which lets the web view follow it as well.
private struct MovedPage<Content: View>: View, Animatable {
    var slide: CGFloat
    var pull: CGFloat
    @ObservedObject var browser: Browser
    let web: BrowserTab
    let stage: Stage
    let content: Content
    @Environment(\.theme) private var theme

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(slide, pull) }
        set {
            slide = newValue.first
            pull = newValue.second
        }
    }

    var body: some View {
        let radius = Stage.radius(pull: pull, slide: slide)
        ZStack {
            theme.page.ignoresSafeArea()
            GeometryReader { area in
                let frame = Stage.frame(in: area.size, pull: pull)
                RoundedRectangle(cornerRadius: radius).fill(theme.page)
                    .shadow(color: .black.opacity(min(pull * 3, 1) * 0.28), radius: 24, y: 10)
                    .frame(width: frame.width, height: frame.height).position(x: frame.midX + slide, y: frame.midY)
                    .onChange(of: area.size, initial: true) { stage.size = area.size }
            }.ignoresSafeArea()
            WebSurface(web: web, inset: theme.inset, stage: stage, settle: theme.move, slide: slide, pull: pull, radius: radius)
                .ignoresSafeArea()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { stage.insets = $0 }
                .clipShape(Screen(radius: radius, insets: stage.insets))
                .scaleEffect(Stage.scale(pull), anchor: center).offset(x: slide, y: Stage.shift(pull, stage.size.height))
            GeometryReader { area in
                if let cover = stage.cover { card(cover, area.size).transition(.opacity) }
                let side = slide < 0 ? 1 : -1
                if slide != 0, let next = browser.neighbor(side) {
                    neighbor(next, area.size).clipShape(RoundedRectangle(cornerRadius: radius))
                        .offset(x: slide + CGFloat(side) * (area.size.width + Stage.gap))
                }
            }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            // Keeps the clock readable over the page.
            Color.clear.frame(maxHeight: .infinity).overlay(alignment: .top) { statusBar }
                .opacity(1 - min(pull * 5, 1)).allowsHitTesting(false)
        }
    }

    /// The middle of the screen, seen from the area between the notch and the home indicator.
    private var center: UnitPoint {
        let height = stage.size.height - stage.insets.top - stage.insets.bottom
        return height > 0 ? UnitPoint(x: 0.5, y: (stage.size.height / 2 - stage.insets.top) / height) : .center
    }

    @ViewBuilder private func neighbor(_ next: Browser.Neighbor, _ size: CGSize) -> some View {
        switch next {
        case .tab(let tab):
            if let image = browser.previews[tab.id], !tab.url.isEmpty {
                card(image, size)
            } else {
                ZStack {
                    theme.page
                    if !tab.url.isEmpty { SiteIcon(image: browser.icon(tab.url), url: tab.url, size: 56) }
                }.frame(width: size.width, height: size.height)
            }
        case .new:
            theme.page.frame(width: size.width, height: size.height)
        }
    }

    private func card(_ image: UIImage, _ size: CGSize) -> some View {
        Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height, alignment: .top).clipped()
    }

    @ViewBuilder private var statusBar: some View {
        if theme.kind == .glass {
            Color.clear.frame(height: 0).background(.ultraThinMaterial, ignoresSafeAreaEdges: .top)
        } else {
            Color.clear.frame(height: 0).background(theme.bar, ignoresSafeAreaEdges: .top)
        }
    }
}

/// The whole screen with round corners, around a view that keeps to the safe area. Without corners nothing is cut off.
private struct Screen: Shape {
    let radius: CGFloat
    let insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        guard radius > 0 else { return Path(rect.insetBy(dx: -500, dy: -500)) }
        let whole = CGRect(x: rect.minX - insets.leading, y: rect.minY - insets.top,
                           width: rect.width + insets.leading + insets.trailing, height: rect.height + insets.top + insets.bottom)
        return Path(roundedRect: whole, cornerRadius: radius, style: .continuous)
    }
}
