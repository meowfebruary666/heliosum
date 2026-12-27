import WebKit

final class BrowserTab: WKWebView, WKWebExtensionTab {
    var desktop = false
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
