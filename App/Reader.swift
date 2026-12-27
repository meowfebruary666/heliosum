import SwiftUI
import WebKit

struct Article: Identifiable {
    let id: URL
    let title: String
    let text: String
}

extension Browser {
    func readArticle() async {
        guard let web, let url = web.url else { return }
        let script = """
        const root = document.querySelector("article") || document.querySelector("main") || document.body;
        return Array.from(root.querySelectorAll("h2, h3, p, blockquote, pre"))
          .filter(e => !e.closest("nav, aside, footer") && !e.parentElement.closest("blockquote"))
          .map(e => e.innerText.trim()).filter(Boolean).join("\\n\\n").slice(0, 500000);
        """
        do {
            let result: Any? = try await withCheckedThrowingContinuation { continuation in
                web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { response in
                    continuation.resume(with: response)
                }
            }
            guard self.web === web, web.url == url else { return }
            guard let text = result as? String, !text.isEmpty else { message = "No article found."; return }
            article = Article(id: url, title: web.title ?? url.host ?? "", text: text)
        } catch { message = error.localizedDescription }
    }
}

struct Reader: View {
    let article: Article
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    var body: some View {
        SheetScreen(title: "Reader", done: SheetAction(title: "Done", icon: "checkmark") { dismiss() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(article.title).font(theme.family == nil ? .largeTitle.bold() : theme.font(.title, .semibold))
                    if let host = Address(article.id.absoluteString)?.host {
                        Text(host).font(theme.label(.footnote)).foregroundStyle(theme.secondary)
                    }
                    Text(article.text).font(theme.family == nil ? .system(.body, design: .serif) : theme.font(.body)).lineSpacing(6)
                    ShareLink(item: article.id) { Label("Share", systemImage: "square.and.arrow.up") }
                        .buttonStyle(ActionStyle(prominent: false))
                }
                .foregroundStyle(theme.text).padding(24).textSelection(.enabled)
                .frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
            }.background(theme.sheet)
        }
    }
}
