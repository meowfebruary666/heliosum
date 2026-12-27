import SwiftUI
import WebKit

@MainActor
final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    @Published private(set) var session: Session
    @Published private(set) var web: BrowserTab?
    @Published var message: String?
    @Published var preparing = true
    @Published var article: Article?
    @Published var download: DownloadFile?
    @Published var icons: [String: UIImage] = [:]
    @Published var privateIcons: [String: UIImage] = [:]
    /// Pictures of pages for the tab overview. Never written to disk.
    @Published private(set) var previews: [UInt64: UIImage] = [:]
    private(set) var views: [UInt64: BrowserTab] = [:]
    private var observations: [NSKeyValueObservation] = []
    private var titles: [UInt64: NSKeyValueObservation] = [:]
    private(set) var addons = AddOns()
    private var ephemeral = WKWebsiteDataStore.nonPersistent()
    private var files: [ObjectIdentifier: URL] = [:]

    var tab: Tab { session.current }
    var url: URL? { web?.url ?? (tab.url.isEmpty ? nil : URL(string: tab.url)) }
    var privateCount: Int { session.tabs.filter { $0.private }.count }

    override init() {
        let saved = (try? String(contentsOf: Core.path, encoding: .utf8)) ?? ""
        if let restored = try? Core.run(saved, "").state {
            session = restored
        } else {
            session = try! Core.run("", "").state!
            message = "Could not restore the last session."
        }
        super.init()
    }

    @discardableResult
    func send(_ command: [String: Any]) -> String? {
        do {
            let result = try Core.send(session, command)
            if let url = result.load { return url }
            guard let next = result.state, let disk = result.disk else {
                message = result.error
                return nil
            }
            session = next
            try Core.save(disk)
            if ["clearHistory", "resetTabs", "remove"].contains(command["op"] as? String) { pruneIcons() }
        } catch { message = error.localizedDescription }
        return nil
    }

    func prepare() async {
        preparing = true
        discardViews()
        for context in addons.contexts.values { try? addons.controller.unload(context) }
        var next = AddOns()
        next.controller.delegate = self
        await next.prepare(session)
        if Task.isCancelled { return }
        addons = next
        activate()
        preparing = false
        await restoreIcons()
        if !next.failures.isEmpty { message = next.failures.joined(separator: "\n") }
    }

    private func discardViews() {
        observations.removeAll()
        for view in views.values { detach(view) }
        views.removeAll()
        titles.removeAll()
        previews.removeAll()
        web = nil
    }

    private func detach(_ view: BrowserTab) {
        if view.owner != nil {
            addons.controller.didCloseTab(view, windowIsClosing: false)
            view.owner = nil
        }
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.stopLoading()
    }

    func change(_ command: [String: Any]) {
        send(command)
        let ids = Set(session.tabs.map(\.id))
        for id in Array(views.keys) where !ids.contains(id) {
            if let closed = views.removeValue(forKey: id) { detach(closed) }
            titles[id] = nil
        }
        previews = previews.filter { ids.contains($0.key) }
        if privateCount == 0 {
            ephemeral = .nonPersistent()
            privateIcons = [:]
        }
        activate()
    }

    func newTab(_ incognito: Bool, request: URLRequest? = nil) {
        change(["op": "new", "private": incognito])
        if let request { web?.load(request) }
    }

    enum Neighbor { case tab(Tab), new }

    /// What a swipe leads to. Past the last tab that is a new one, like in Safari.
    func neighbor(_ offset: Int) -> Neighbor? {
        let group = session.tabs.filter { $0.private == tab.private }
        guard let index = group.firstIndex(where: { $0.id == tab.id }) else { return nil }
        if group.indices.contains(index + offset) { return .tab(group[index + offset]) }
        return offset > 0 && !tab.url.isEmpty ? .new : nil
    }

    /// Moves to a neighboring tab.
    func step(_ offset: Int) {
        guard let next = neighbor(offset) else { return }
        capture()
        switch next {
        case .tab(let tab): change(["op": "select", "id": tab.id])
        case .new: newTab(tab.private)
        }
    }

    /// Takes a picture of the current page for the tab overview.
    func capture(then: @escaping () -> Void = {}) {
        guard let view = web, view.url != nil, view.window != nil, view.bounds.width > 0 else {
            then()
            return
        }
        let id = tab.id
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 360
        view.takeSnapshot(with: configuration) { [weak self] image, _ in
            if let self, let image, self.views[id] === view { self.previews[id] = image }
            then()
        }
    }

    @objc private func pulled(_ control: UIRefreshControl) {
        guard let view = views.values.first(where: { $0.scrollView.refreshControl === control }), view.url != nil else {
            control.endRefreshing()
            return
        }
        view.reload()
    }

    private func activate() {
        if let existing = views[tab.id] { observe(existing); return }
        let configuration = WKWebViewConfiguration()
        configuration.applicationNameForUserAgent = BrowserTab.agent
        configuration.allowsInlineMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        if tab.private { configuration.websiteDataStore = ephemeral }
        else { configuration.webExtensionController = addons.controller }
        PageFont.install(in: configuration.userContentController)
        if let rules = addons.rules { configuration.userContentController.add(rules) }
        // Pages can start loading before the tab is on screen. Without a size they would not be laid out for a phone.
        let view = BrowserTab(frame: UIScreen.main.bounds, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.isFindInteractionEnabled = true
        view.navigationDelegate = self
        view.uiDelegate = self
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        view.scrollView.refreshControl = refresh
        views[tab.id] = view
        let id = tab.id
        // Some pages set their title after loading.
        titles[id] = (view as WKWebView).observe(\.title, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.fillTitle(id) }
        }
        if !tab.private {
            view.owner = self
            addons.controller.didOpenTab(view)
        }
        observe(view)
        if !tab.url.isEmpty, let saved = URL(string: tab.url), ["http", "https"].contains(saved.scheme ?? "") {
            view.load(URLRequest(url: saved))
        }
    }

    private func observe(_ view: BrowserTab) {
        let previous = web
        web = view
        if view.owner != nil && previous !== view {
            addons.controller.didActivateTab(view, previousActiveTab: previous?.owner == nil ? nil : previous)
        }
        func watch<T>(_ path: KeyPath<WKWebView, T>) -> NSKeyValueObservation {
            (view as WKWebView).observe(path, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
        }
        observations = [watch(\.estimatedProgress), watch(\.isLoading), watch(\.url),
                        watch(\.canGoBack), watch(\.canGoForward), watch(\.title)]
    }

    private func fillTitle(_ id: UInt64) {
        guard let view = views[id], let title = view.title, !title.isEmpty,
              let tab = session.tabs.first(where: { $0.id == id }), tab.title.isEmpty,
              !tab.url.isEmpty, tab.url == view.url?.absoluteString else { return }
        send(["op": "visit", "id": id, "url": tab.url, "title": title])
    }

    func go(_ text: String) {
        guard let address = send(["op":"go", "text":text]), let target = URL(string: address) else { return }
        web?.load(URLRequest(url: target))
    }

    func zoom(_ level: CGFloat) {
        objectWillChange.send()
        web?.pageZoom = min(max(level, 0.5), 3)
    }

    func clearData() async {
        preparing = true
        discardViews()
        ephemeral = .nonPersistent()
        privateIcons = [:]
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        send(["op":"resetTabs"])
        activate()
        preparing = false
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        view.scrollView.refreshControl?.endRefreshing()
        guard let id = views.first(where: { $0.value === view })?.key, let url = view.url else { return }
        if let page = view as? BrowserTab, page.owner != nil {
            addons.controller.didChangeTabProperties([.title, .URL, .loading], for: page)
        }
        send(["op":"visit", "id":id, "url":url.absoluteString, "title":view.title ?? ""])
        let incognito = session.tabs.first { $0.id == id }?.private ?? true
        Task { await updateIcon(view, incognito: incognito) }
    }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        view.scrollView.refreshControl?.endRefreshing()
        let e = error as NSError
        if view === web && e.code != NSURLErrorCancelled && !(e.domain == "WebKitErrorDomain" && e.code == 102) {
            message = e.localizedDescription
        }
    }

    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView(view, didFailProvisionalNavigation: navigation, withError: error)
    }

    private func dialog(_ view: WKWebView, _ frame: WKFrameInfo, _ message: String,
                        cancel: Bool, initial: String? = nil, result: @escaping (String?) -> Void) {
        guard view === web, let host = view.window?.rootViewController,
              host.presentedViewController == nil else { result(nil); return }
        Dialog(title: frame.securityOrigin.host, message: message, field: initial, cancel: cancel ? "Cancel" : nil)
            .show(from: host, answer: result)
    }

    func webView(_ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        dialog(view, frame, message, cancel: false) { _ in completionHandler() }
    }

    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        dialog(view, frame, message, cancel: true) { completionHandler($0 != nil) }
    }

    func webView(_ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        dialog(view, frame, prompt, cancel: true, initial: defaultText ?? "", result: completionHandler)
    }

    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { view.reload() }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        if action.targetFrame?.isMainFrame != false && !["https","http","about","blob"].contains(scheme) {
            decisionHandler(.cancel, preferences)
            if action.navigationType == .linkActivated, ["mailto","tel","sms"].contains(scheme),
               let destination = action.request.url { UIApplication.shared.open(destination) }
            return
        }
        if action.targetFrame?.isMainFrame == true, let page = view as? BrowserTab {
            preferences.preferredContentMode = page.desktop ? .desktop : .mobile
        }
        decisionHandler(action.shouldPerformDownload ? .download : .allow, preferences)
    }

    func webView(_ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, view === web, let scheme = action.request.url?.scheme,
           ["http","https"].contains(scheme) {
            newTab(tab.private, request: action.request)
        }
        return nil
    }

    /// Adds Helium's own choices above the system ones when a link is held.
    func webView(_ view: WKWebView, contextMenuConfigurationForElement element: WKContextMenuElementInfo,
                 completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        guard let link = element.linkURL, ["http", "https"].contains(link.scheme?.lowercased() ?? "") else {
            completionHandler(nil)
            return
        }
        let incognito = tab.private
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] suggested in
            func open(_ title: String, _ image: String, _ incognito: Bool) -> UIAction {
                UIAction(title: title, image: UIImage(systemName: image)) { _ in
                    self?.capture()
                    self?.newTab(incognito, request: URLRequest(url: link))
                }
            }
            var own = [open("Open in New Tab", "plus.square", incognito)]
            if !incognito { own.append(open("Open in Incognito Tab", "sunglasses", true)) }
            return UIMenu(children: [UIMenu(options: .displayInline, children: own) as UIMenuElement] + suggested)
        })
    }

    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        decisionHandler(response.canShowMIMEType && disposition?.lowercased().hasPrefix("attachment") != true ? .allow : .download)
    }

    func webView(_ view: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func webView(_ view: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let name = (suggestedFilename as NSString).lastPathComponent
        guard !["", "/", ".", ".."].contains(name) else { completionHandler(nil); return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let file = folder.appendingPathComponent(name)
            files[ObjectIdentifier(download)] = file
            completionHandler(file)
        } catch { completionHandler(nil); message = error.localizedDescription }
    }
    func downloadDidFinish(_ download: WKDownload) {
        if let url = files.removeValue(forKey: ObjectIdentifier(download)) { self.download = DownloadFile(url: url) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let url = files.removeValue(forKey: ObjectIdentifier(download)) { DownloadFile(url: url).remove() }
        message = error.localizedDescription
    }
}

struct DownloadFile: Identifiable {
    let url: URL
    var id: URL { url }
    func remove() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
