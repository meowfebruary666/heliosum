import AppIntents
import SwiftUI
import WebKit

// MARK: Web page

/// Shows the current tab edge to edge. The bar is reported as safe area, so pages keep
/// their last lines and fixed footers above it.
struct WebSurface: UIViewControllerRepresentable {
    let web: BrowserTab
    let inset: CGFloat
    let scrolled: (Bool) -> Void

    func makeUIViewController(context: Context) -> WebController { WebController() }

    func updateUIViewController(_ controller: WebController, context: Context) {
        controller.scrolled = scrolled
        if controller.additionalSafeAreaInsets.bottom != inset { controller.additionalSafeAreaInsets.bottom = inset }
        controller.show(web)
    }
}

final class WebController: UIViewController {
    var scrolled: (Bool) -> Void = { _ in }
    private weak var web: BrowserTab?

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

    /// Reading down shrinks the bar and any clear move up brings it back, like in Safari.
    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed, let scroll = web?.scrollView else { return }
        let speed = gesture.velocity(in: view).y
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        if speed < -80, top > 30, scroll.contentSize.height > scroll.bounds.height * 1.2 {
            scrolled(true)
        } else if speed > 250 || top <= 0 {
            scrolled(false)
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
