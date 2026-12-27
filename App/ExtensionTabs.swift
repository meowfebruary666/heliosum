import WebKit

final class BrowserTab: WKWebView, WKWebExtensionTab {
    /// Safari's version follows the system's.
    private static let version: String = {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return "Version/\(system.majorVersion).\(system.minorVersion)"
    }()
    /// WebKit leaves out Safari's name. Without it, websites take the app for something other than a phone's browser.
    static let agent = "\(version) Mobile/15E148 Safari/604.1"
    private static let desktopAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) \(version) Safari/605.1.15"

    /// Asks for desktop sites, as Safari on a Mac.
    var desktop = false {
        didSet { customUserAgent = desktop ? Self.desktopAgent : nil }
    }
    weak var owner: Browser?
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { owner }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { self }
    func isSelected(for context: WKWebExtensionContext) -> Bool { owner?.web === self }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !isLoading }
}

extension Browser: WKWebExtensionWindow, WKWebExtensionControllerDelegate {
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        session.tabs.compactMap { $0.private ? nil : views[$0.id] }
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        tab.private ? nil : web
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                openWindowsFor context: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        [self]
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                focusedWindowFor context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        tab.private ? nil : self
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                openNewTabUsing configuration: WKWebExtension.TabConfiguration,
                                for context: WKWebExtensionContext,
                                completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
        guard !preparing, let url = configuration.url else {
            completionHandler(nil, CocoaError(.userCancelled))
            return
        }
        if ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            newTab(false, request: URLRequest(url: url))
            completionHandler(web, nil)
        } else {
            completionHandler(nil, show(url, of: context) ? nil : CocoaError(.userCancelled))
        }
    }

    func webExtensionController(_ controller: WKWebExtensionController, openOptionsPageFor context: WKWebExtensionContext,
                                completionHandler: @escaping ((any Error)?) -> Void) {
        completionHandler(showOptions(of: context) ? nil : CocoaError(.userCancelled))
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissions permissions: Set<WKWebExtension.Permission>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void) {
        ask(context, for: permissions.map(\.rawValue)) { completionHandler($0 ? permissions : [], nil) }
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissionMatchPatterns patterns: Set<WKWebExtension.MatchPattern>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void) {
        ask(context, for: patterns.map(\.string)) { completionHandler($0 ? patterns : [], nil) }
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionToAccess urls: Set<URL>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext,
                                completionHandler: @escaping (Set<URL>, Date?) -> Void) {
        ask(context, for: Array(Set(urls.compactMap(\.host)))) { completionHandler($0 ? urls : [], nil) }
    }

    private func ask(_ context: WKWebExtensionContext, for access: [String], answer: @escaping (Bool) -> Void) {
        Dialog(title: "Allow \(context.webExtension.displayName ?? "this extension")?",
               message: access.sorted().joined(separator: "\n"), confirm: "Allow", cancel: "Don’t Allow")
            .show { answer($0 != nil) }
    }

    @discardableResult
    func showOptions(of context: WKWebExtensionContext) -> Bool {
        context.optionsPageURL.map { show($0, of: context) } ?? false
    }

    /// Pages that belong to an extension need its own web view, so they open in a sheet.
    private func show(_ url: URL, of context: WKWebExtensionContext) -> Bool {
        guard let configuration = context.webViewConfiguration, let front = Dialog.front else { return false }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: url))
        let page = UIViewController()
        page.view = view
        page.title = context.webExtension.displayName
        let bar = UINavigationController(rootViewController: page)
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak bar] _ in
            bar?.dismiss(animated: true)
        })
        Theme.current.apply(to: bar)
        front.present(bar, animated: true)
        return true
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                presentActionPopup action: WKWebExtension.Action,
                                for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        guard !tab.private, let presenter = web?.window?.rootViewController,
              presenter.presentedViewController == nil, let popup = action.popupViewController else {
            completionHandler(CocoaError(.userCancelled))
            return
        }
        popup.modalPresentationStyle = .pageSheet
        presenter.present(popup, animated: true) { completionHandler(nil) }
    }
}
