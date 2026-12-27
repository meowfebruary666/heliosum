import SwiftUI
import WebKit

/// Shows web pages in the font of the chosen theme.
///
/// The script runs apart from the page's own scripts. It adds the font and the style through objects
/// rather than page content, so sites that forbid outside fonts and styles are covered too.
final class PageFont: NSObject, WKScriptMessageHandlerWithReply {
    static let storage = "pageFont"
    static let shared = PageFont()

    /// Code and icon fonts keep their own type: icon fonts would otherwise turn into words or boxes.
    private static let script = """
    (() => {
      const name = "Helium Page Font", sheet = new CSSStyleSheet();
      const kept = 'pre, pre *, code, code *, kbd, samp, tt, textarea, i, svg *, math, math *, mat-icon, ion-icon, '
        + '[class*="icon" i], [class*="symbol" i], [class*="glyph" i], [class^="fa-"], [class*=" fa-"], '
        + '[class~="fa"], [class~="fas"], [class~="fab"], [class~="far"], [class*="mono" i], [class*="katex" i], '
        + '[class*="mjx" i], [aria-hidden="true"]';
      let faces = [], active = false;
      const attach = () => {
        if (active && !document.adoptedStyleSheets.includes(sheet))
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      };
      const bytes = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));
      window.heliumFont = theme => {
        faces.forEach(face => document.fonts.delete(face));
        faces = [];
        active = !!theme;
        if (!theme) { sheet.replaceSync(""); return; }
        if (theme.regular) {
          faces = [new FontFace(name, bytes(theme.regular), { weight: "1 500" }),
                   new FontFace(name, bytes(theme.bold), { weight: "501 1000" })];
          faces.forEach(face => document.fonts.add(face));
        }
        const family = theme.regular ? `"${name}", -apple-system` : "-apple-system";
        // The unused names outrank rules that sites mark as important.
        sheet.replaceSync(`*:not(#helium#page#font):not(${kept}) { font-family: ${family}, sans-serif !important; }`);
        attach();
      };
      document.addEventListener("DOMContentLoaded", attach);
      window.addEventListener("load", attach);
      webkit.messageHandlers.pageFont.postMessage(null).then(window.heliumFont, () => {});
    })();
    """

    static func install(in controller: WKUserContentController) {
        controller.addScriptMessageHandler(shared, contentWorld: .defaultClient, name: "pageFont")
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .defaultClient))
    }

    /// Every frame of every page asks for the font, so it is read only once.
    private static var loaded: [String: [String: String]] = [:]

    /// The font for the theme in use, or nil when pages keep their own.
    @MainActor static func current() -> [String: String]? {
        let settings = UserDefaults.standard
        guard settings.object(forKey: storage) as? Bool ?? true else { return nil }
        let theme = Theme.of(settings.string(forKey: Theme.storage).flatMap(Theme.Kind.init) ?? .helium)
        // Helium itself leaves pages alone.
        if theme.kind == .helium { return nil }
        guard let family = theme.family else { return ["family": "system"] }
        if let known = loaded[family] { return known }
        func font(_ face: String) -> String? {
            Bundle.main.url(forResource: "\(family)-\(face)", withExtension: "ttf")
                .flatMap { try? Data(contentsOf: $0) }?.base64EncodedString()
        }
        guard let regular = font("Regular"), let bold = font("SemiBold") else { return nil }
        loaded[family] = ["regular": regular, "bold": bold]
        return loaded[family]
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        replyHandler(Self.current() ?? NSNull(), nil)
    }
}

extension Browser {
    /// Changes the font of pages that are already open.
    func applyPageFont() {
        let font: Any = PageFont.current() ?? NSNull()
        for view in views.values where view.url != nil {
            view.callAsyncJavaScript("window.heliumFont?.(font)", arguments: ["font": font],
                                     in: nil, in: .defaultClient, completionHandler: nil)
        }
    }
}
