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

struct AddressBar: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    @Binding var editing: Bool
    @State private var draft = ""
    @State private var original = ""
    @FocusState private var focused: Bool
    @Environment(\.verticalSizeClass) private var height

    private var suggestions: [Suggestion] {
        guard editing, draft != original else { return [] }
        return Suggestion.matching(draft, in: browser.session, limit: height == .compact ? 2 : 6)
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if editing { field } else { resting }
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.bar, maxHeight: Metrics.bar)
            .background(alignment: .top) {
                let items = suggestions
                if items.isEmpty {
                    RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.field)
                } else {
                    results(items)
                }
            }
            if editing {
                Button("Cancel") { stop() }.font(.subheadline).foregroundStyle(Palette.secondary)
                    .frame(minHeight: Metrics.bar)
            }
        }.buttonStyle(.plain)
    }

    private func stop() {
        focused = false
        editing = false
    }

    private func open(_ target: String) {
        stop()
        browser.go(target)
    }

    // MARK: Showing the current address

    private var resting: some View {
        HStack(spacing: 0) {
            if let url = browser.url {
                siteInfo(url)
            } else {
                Image(systemName: "magnifyingglass").modifier(FieldIcon()).accessibilityHidden(true)
            }
            Button {
                original = browser.url?.absoluteString ?? ""
                draft = original
                editing = true
            } label: {
                HStack(spacing: 0) {
                    if let address = browser.url.flatMap({ Address($0.absoluteString) }) {
                        // Long hosts lose their beginning, so the real domain always stays visible.
                        Text(address.host).truncationMode(.head).foregroundStyle(Palette.text).layoutPriority(1)
                        Text(address.path).truncationMode(.tail).foregroundStyle(Palette.secondary.opacity(0.75))
                    } else {
                        ViewThatFits(in: .horizontal) {
                            Text("Search \(browser.session.engine) or type URL")
                            Text("Search or type URL")
                        }.foregroundStyle(Palette.secondary.opacity(0.75))
                    }
                }
                .font(.subheadline).lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityLabel("Address").accessibilityValue(browser.url?.host ?? "Search or type URL")
            .accessibilityIdentifier("address")
            if !browser.tab.private && !browser.tab.url.isEmpty { star } else { Spacer().frame(width: 8) }
        }
        .overlay(alignment: .bottomLeading) { LoadingLine(loading: web.isLoading, progress: web.estimatedProgress) }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
    }

    private func siteInfo(_ url: URL) -> some View {
        let secure = url.scheme == "https" && web.hasOnlySecureContent
        return Menu {
            Section(url.host ?? "") {
                Label(secure ? "Connection is secure" : "Connection is not secure",
                      systemImage: secure ? "lock" : "exclamationmark.triangle")
                Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = url }
            }
        } label: {
            if url.scheme == "http" {
                Label("Not secure", systemImage: "exclamationmark.triangle").labelStyle(.titleAndIcon)
                    .font(.caption.weight(.medium)).foregroundStyle(Palette.error).fixedSize()
                    .padding(.horizontal, 8).frame(height: Metrics.bar)
            } else {
                TuneMark().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .frame(width: 16, height: 16).modifier(FieldIcon())
            }
        }.accessibilityLabel(secure ? "Site information, secure" : "Site information, not secure")
    }

    private var star: some View {
        let saved = browser.session.bookmarks.contains { $0.url == browser.tab.url }
        return Button(saved ? "Remove Bookmark" : "Bookmark This Tab", systemImage: saved ? "star.fill" : "star") {
            if saved { browser.send(["op": "remove", "url": browser.tab.url]) } else { browser.send(["op": "bookmark"]) }
        }.labelStyle(.iconOnly).modifier(FieldIcon(color: saved ? Palette.accent : Palette.secondary))
    }

    // MARK: Editing

    private var field: some View {
        HStack(spacing: 0) {
            Image(systemName: "magnifyingglass").modifier(FieldIcon()).accessibilityHidden(true)
            TextField("Search \(browser.session.engine) or type URL", text: $draft)
                .tint(Palette.accent).focused($focused).font(.subheadline).foregroundStyle(Palette.text)
                .keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go).onSubmit { open(draft) }
                .onAppear { focused = true }
                .onChange(of: focused) { if !focused { editing = false } }
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                    ($0.object as? UITextField)?.selectAll(nil)
                }
            if !draft.isEmpty {
                Button("Clear", systemImage: "xmark") { draft = "" }.labelStyle(.iconOnly).modifier(FieldIcon())
            }
        }
    }

    private func results(_ items: [Suggestion]) -> some View {
        VStack(spacing: 2) {
            ForEach(items) { item in
                Button { open(item.target) } label: {
                    HStack(spacing: 0) {
                        icon(item).frame(width: Metrics.bar - 4)
                        Text(item.title).foregroundStyle(Palette.text).layoutPriority(1)
                        if !item.detail.isEmpty {
                            Text(" – " + item.detail)
                                .foregroundStyle(item.kind == .search ? Palette.secondary : Palette.accent)
                        }
                        Spacer(minLength: 8)
                    }
                    .font(.subheadline).lineLimit(1).frame(height: 40).contentShape(Rectangle())
                    .background(item == items.first ? Palette.highlight : .clear,
                                in: RoundedRectangle(cornerRadius: Metrics.radius))
                }.accessibilityIdentifier("suggestion")
            }
        }
        .padding(EdgeInsets(top: Metrics.bar + 3, leading: 4, bottom: 4, trailing: 4))
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: Metrics.popupRadius).fill(Palette.popup)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
        .overlay { RoundedRectangle(cornerRadius: Metrics.popupRadius).stroke(Palette.outline, lineWidth: 1) }
    }

    @ViewBuilder private func icon(_ item: Suggestion) -> some View {
        if let image = item.kind == .search ? nil : browser.icon(item.target) {
            SiteIcon(image: image, url: item.target)
        } else {
            let name = switch item.kind {
            case .search: "magnifyingglass"
            case .address: "globe"
            case .bookmark: "star"
            case .history: "clock"
            }
            Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
        }
    }
}

private struct FieldIcon: ViewModifier {
    var color = Palette.secondary
    func body(content: Content) -> some View {
        content.font(.system(size: 14, weight: .medium)).foregroundStyle(color)
            .frame(width: Metrics.bar, height: Metrics.bar).contentShape(Rectangle())
    }
}

/// Helium's loading indicator: a thin glowing line along the bottom of the address bar.
private struct LoadingLine: View {
    let loading: Bool
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bright = false

    var body: some View {
        GeometryReader { area in
            if loading {
                ZStack(alignment: .bottomTrailing) {
                    Capsule().fill(Palette.accent.opacity(0.64)).frame(height: 1.25)
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: Palette.accent.opacity(0.18), location: 0.45),
                                           .init(color: Palette.accent.opacity(0.68), location: 0.82),
                                           .init(color: Palette.accent, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 4).blur(radius: 4).opacity(bright ? 0.88 : 0.5)
                }
                .frame(width: area.size.width * max(progress, 0.05), height: area.size.height, alignment: .bottom)
                .animation(.easeOut(duration: 0.18), value: progress)
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
                .onAppear {
                    if !still { withAnimation(.easeInOut(duration: 0.7).repeatForever()) { bright = true } }
                }
                .onDisappear { bright = false }
            }
        }
        .animation(.easeOut(duration: 0.32), value: loading)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
