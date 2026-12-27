import AppIntents
import SwiftUI
import WebKit

// MARK: Web page

/// Shows the current tab edge to edge. The bar is reported as safe area, so pages keep
/// their last lines and fixed footers above it.
struct WebSurface: UIViewControllerRepresentable {
    let web: BrowserTab
    let inset: CGFloat
    let stage: Stage
    let settle: Animation
    let slide: CGFloat
    let pull: CGFloat
    let radius: CGFloat

    func makeUIViewController(context: Context) -> WebController { WebController() }

    func updateUIViewController(_ controller: WebController, context: Context) {
        controller.stage = stage
        controller.settle = settle
        if controller.additionalSafeAreaInsets.bottom != inset { controller.additionalSafeAreaInsets.bottom = inset }
        controller.show(web)
        controller.move(slide: slide, pull: pull, radius: radius)
    }
}

final class WebController: UIViewController {
    var stage: Stage?
    var settle = Animation.snappy
    private weak var web: BrowserTab?
    private var last: CGFloat = 0

    func show(_ next: BrowserTab) {
        guard next !== web || next.superview !== view else { return }
        web?.scrollView.panGestureRecognizer.removeTarget(self, action: #selector(pan))
        if web?.superview === view { web?.removeFromSuperview() }
        web = next
        next.frame = view.bounds
        next.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(next)
        next.scrollView.panGestureRecognizer.addTarget(self, action: #selector(pan))
    }

    /// Moves only what is drawn. A transform on the web view would change its safe area and make the page jump.
    func move(slide: CGFloat, pull: CGFloat, radius: CGFloat) {
        let scale = Stage.scale(pull)
        view.layer.sublayerTransform = CATransform3DConcat(
            CATransform3DMakeScale(scale, scale, 1),
            CATransform3DMakeTranslation(slide, Stage.shift(pull, view.bounds.height), 0))
        guard let layer = web?.layer, layer.cornerRadius != radius else { return }
        layer.cornerCurve = .continuous
        layer.cornerRadius = radius
        layer.masksToBounds = radius > 0
    }

    /// Reading down shrinks the bar as far as the finger moves, and moving up brings it back.
    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard let stage, let scroll = web?.scrollView else { return }
        let place = gesture.translation(in: view).y
        let atTop = scroll.contentOffset.y + scroll.adjustedContentInset.top <= 0
        let long = scroll.contentSize.height > scroll.bounds.height * 1.2
        switch gesture.state {
        case .began:
            last = place
        case .changed:
            let step = min(max(last - place, -60), 60)
            last = place
            guard Motion.on, long || stage.collapse > 0 else { return }
            let next = atTop && step < 0 ? 0 : min(max(stage.collapse + step / Stage.reach, 0), 1)
            if next != stage.collapse { stage.collapse = next }
        case .ended, .cancelled, .failed:
            let speed = gesture.velocity(in: view).y
            let target = long ? Stage.target(collapse: stage.collapse, speed: speed, atTop: atTop) : 0
            if target != stage.collapse { withAnimation(settle) { stage.collapse = target } }
        default: break
        }
    }
}

// MARK: Opening from outside the app

/// What Home Screen actions, Siri and Shortcuts ask the browser to do.
@MainActor
final class Launch: ObservableObject {
    enum Request: Equatable { case tab, incognito, search(String) }
    static let shared = Launch()
    @Published var request: Request?

    func accept(_ item: UIApplicationShortcutItem) {
        request = item.type == "incognito" ? .incognito : .tab
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.shortcutItems = [
            UIApplicationShortcutItem(type: "tab", localizedTitle: "New Tab", localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "plus.square"), userInfo: nil),
            UIApplicationShortcutItem(type: "incognito", localizedTitle: "New Incognito Tab", localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "sunglasses"), userInfo: nil)
        ]
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { Launch.shared.accept(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        Launch.shared.accept(item)
        completionHandler(true)
    }
}

struct NewTabIntent: AppIntent {
    static let title: LocalizedStringResource = "New Tab"
    static let openAppWhenRun = true

    @Parameter(title: "Incognito", default: false) var incognito: Bool

    @MainActor func perform() async throws -> some IntentResult {
        Launch.shared.request = incognito ? .incognito : .tab
        return .result()
    }
}

struct SearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Search or Open Address"
    static let openAppWhenRun = true

    @Parameter(title: "Search or address") var text: String

    @MainActor func perform() async throws -> some IntentResult {
        Launch.shared.request = .search(text)
        return .result()
    }
}

struct HeliumShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SearchIntent(), phrases: ["Search with \(.applicationName)"],
                    shortTitle: "Search", systemImageName: "magnifyingglass")
        AppShortcut(intent: NewTabIntent(), phrases: ["Open a new tab in \(.applicationName)"],
                    shortTitle: "New Tab", systemImageName: "plus.square")
    }
}
