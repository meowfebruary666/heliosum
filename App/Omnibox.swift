import SwiftUI

struct Suggestion: Identifiable, Equatable {
    enum Kind { case search, address, bookmark, history }
    let kind: Kind
    let title: String
    let detail: String
    /// What to open: an address, or the text as typed.
    let target: String
    var id: String { "\(kind) \(target)" }

    /// What was typed comes first, then matching bookmarks and history.
    static func matching(_ draft: String, in session: Session, limit: Int) -> [Suggestion] {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, limit > 0 else { return [] }
        var items: [Suggestion] = []
        if let address = try? Core.send(session, ["op": "go", "text": text]).load {
            let parts = URLComponents(string: address)
            let host = Address(address)?.host ?? address
            if parts?.queryItems?.first(where: { $0.name == "q" })?.value == text {
                items.append(Suggestion(kind: .search, title: text, detail: "\(session.engine) Search", target: text))
            } else if text.hasPrefix("!") {
                items.append(Suggestion(kind: .search, title: text, detail: "Search \(host)", target: text))
            } else {
                items.append(Suggestion(kind: .address, title: host + (Address(address)?.path ?? ""),
                                        detail: "", target: address))
            }
        }
        if text.hasPrefix("!") { return items }
        var seen = Set(items.map(\.target))
        for (kind, pages) in [(Kind.bookmark, session.bookmarks), (.history, session.history)] {
            for page in pages where items.count < limit {
                guard page.title.localizedCaseInsensitiveContains(text)
                        || page.url.localizedCaseInsensitiveContains(text), seen.insert(page.url).inserted else { continue }
                items.append(Suggestion(kind: kind, title: page.label,
                                        detail: Address(page.url)?.host ?? page.url, target: page.url))
            }
        }
        return items
    }
}

/// The address while it is being edited.
struct AddressField: View {
    @ObservedObject var browser: Browser
    @Binding var draft: String
    @Binding var editing: Bool
    @Environment(\.theme) private var theme
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "magnifyingglass").modifier(FieldIcon()).accessibilityHidden(true)
            TextField("Search \(browser.session.engine) or type URL", text: $draft)
                .tint(theme.accent).focused($focused).font(theme.font(.body)).foregroundStyle(theme.text)
                .keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go).onSubmit {
                    editing = false
                    browser.go(draft)
                }
                .onAppear { focused = true }
                .onChange(of: focused) { if !focused { editing = false } }
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                    ($0.object as? UITextField)?.selectAll(nil)
                }
                .accessibilityIdentifier("field")
            if !draft.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { draft = "" }.buttonStyle(IconStyle(icon: FieldIcon()))
            }
        }
    }
}

/// Covers the page while the address is edited: suggestions for what was typed, or the new tab page.
struct SearchPage: View {
    @ObservedObject var browser: Browser
    let draft: String
    let open: (String) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        // The current address is filled in when editing starts. Suggest only once it changes.
        let items = draft == browser.url?.absoluteString ? [] : Suggestion.matching(draft, in: browser.session, limit: 8)
        Group {
            if items.isEmpty {
                NewTabPage(browser: browser, open: open)
            } else {
                ScrollView {
                    VStack(spacing: 2) { ForEach(items) { row($0, first: $0 == items.first) } }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
        }
        .background(theme.page.ignoresSafeArea())
    }

    private func row(_ item: Suggestion, first: Bool) -> some View {
        Button { open(item.target) } label: {
            HStack(spacing: 14) {
                icon(item).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(theme.font(.body)).foregroundStyle(theme.text)
                    if !item.detail.isEmpty {
                        Text(item.detail).font(theme.label(.caption))
                            .foregroundStyle(item.kind == .search ? theme.secondary : theme.accent)
                    }
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1).padding(.horizontal, 12).frame(minHeight: 52).contentShape(Rectangle())
            .background(first ? theme.highlight : .clear, in: RoundedRectangle(cornerRadius: min(theme.radius, 16)))
        }.buttonStyle(PressStyle()).accessibilityIdentifier("suggestion")
    }

    @ViewBuilder private func icon(_ item: Suggestion) -> some View {
        if let image = item.kind == .search ? nil : browser.icon(item.target) {
            SiteIcon(image: image, url: item.target, size: 20)
        } else {
            let name = switch item.kind {
            case .search: "magnifyingglass"
            case .address: "globe"
            case .bookmark: "star"
            case .history: "clock"
            }
            Image(systemName: name).font(.system(size: 16, weight: .medium)).foregroundStyle(theme.secondary)
        }
    }
}
