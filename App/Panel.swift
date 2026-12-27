import SwiftUI
import UniformTypeIdentifiers

struct BrowserPanel: View {
    @ObservedObject var browser: Browser
    let panel: Panel
    let reload: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage(Theme.storage) private var look = Theme.Kind.helium
    @AppStorage(Tint.storage) private var tint = Tint.purple
    @AppStorage(PageFont.storage) private var pageFont = true
    @AppStorage(Motion.storage) private var motion = true
    @State private var spots: [String: CGPoint] = [:]
    @State private var query = ""
    @State private var changed = false
    @State private var importing = false
    @State private var candidate: ExtensionFile?
    @State private var removed = Set<URL>()

    var body: some View {
        SheetScreen(title: panel.rawValue, done: SheetAction(title: "Done", icon: "checkmark") { dismiss() }) {
            switch panel {
            case .history, .bookmarks: library
            case .settings: settings
            }
        }
        .onDisappear { if changed { reload() } }
    }

    private var library: some View {
        let pages = panel == .history ? browser.session.history : browser.session.bookmarks
        let matches = pages.filter {
            query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) || $0.url.localizedCaseInsensitiveContains(query)
        }
        let prompt = panel == .history ? "Search history" : "Search bookmarks"
        let list = List {
            ForEach(matches) { page in
                Button {
                    browser.go(page.url)
                    dismiss()
                } label: {
                    PageRow(icon: browser.icon(page.url), title: page.label, url: page.url)
                }
                .listRowBackground(Color.clear).listRowSeparatorTint(theme.outline)
                .listRowSeparator(theme.kind == .material || theme.kind == .nothing ? .hidden : .automatic)
                .swipeActions {
                    if panel == .bookmarks {
                        Button("Remove", role: .destructive) { browser.send(["op":"remove","url":page.url]) }.tint(theme.error)
                    }
                }
            }
            if panel == .history && !pages.isEmpty {
                RowButton(title: "Clear History", icon: "trash", destructive: true) {
                    Sparks.shared.fireEverywhere()
                    withAnimation { _ = browser.send(["op":"clearHistory"]) }
                }
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain).modifier(SheetStyle())
        .overlay {
            if matches.isEmpty {
                EmptyNote(title: query.isEmpty ? (panel == .history ? "No history" : "No bookmarks") : "No results",
                          icon: query.isEmpty ? (panel == .history ? "clock" : "star") : "magnifyingglass")
            }
        }
        return Group {
            if theme.kind == .glass {
                list.searchable(text: $query, prompt: prompt)
            } else {
                VStack(spacing: 0) {
                    SearchBox(prompt: prompt, text: $query)
                    list
                }
            }
        }
    }

    private func option(_ name: String, _ path: KeyPath<Session, Bool>) -> Binding<Bool> {
        Binding(get: { browser.session[keyPath: path] }, set: { _ in
            browser.send(["op":"toggle","name":name])
            changed = true
        })
    }

    private static let stores = [
        (name: "Chrome Web Store", url: URL(string: "https://chromewebstore.google.com/category/extensions")!),
        (name: "Firefox Add-ons", url: URL(string: "https://addons.mozilla.org/firefox/extensions/")!),
        (name: "Edge Add-ons", url: URL(string: "https://microsoftedge.microsoft.com/addons/Microsoft-Edge-Extensions-Home")!)
    ]
    private static let packages = [.zip] + ["crx", "xpi"].compactMap { UTType(filenameExtension: $0) }

    private var settings: some View {
        ThemedList {
            ThemedSection(title: "Theme",
                          footer: "The Helium theme keeps each website’s own font. Code and icons always do. Animations also rest in Low Power Mode and with Reduce Motion.") {
                HStack(spacing: 10) {
                    ForEach(Theme.Kind.allCases) { kind in
                        Button { choose(kind) } label: { ThemePreview(theme: .of(kind), selected: look == kind) }
                            .buttonStyle(PressStyle()).accessibilityLabel(kind.name)
                            .onGeometryChange(for: CGPoint.self) { area in
                                let frame = area.frame(in: .global)
                                return CGPoint(x: frame.midX, y: frame.midY)
                            } action: { spots[kind.id] = $0 }
                            .accessibilityAddTraits(look == kind ? .isSelected : [])
                    }
                }.padding(.vertical, 6).sensoryFeedback(.selection, trigger: look)
                if look == .material { swatches }
                Toggle("Use theme font on websites", isOn: $pageFont)
                Toggle("Animations", isOn: $motion)
            }
            ThemedSection(title: "Search engine") {
                ForEach(["DuckDuckGo", "Brave", "Google"], id: \.self) { name in
                    ChoiceRow(title: name, selected: browser.session.engine == name) {
                        browser.send(["op":"engine","name":name])
                    }
                }
            }
            ThemedSection(title: "Privacy and security") {
                Toggle("Block common trackers", isOn: option("blocker", \.blocker))
            }
            ThemedSection(title: "Extensions") {
                if #available(iOS 18.6, *) {
                    Toggle("uBlock Origin Lite", isOn: option("ublock", \.ublock))
                }
                Toggle("Reading Focus", isOn: option("focus", \.focus))
                Toggle("High Contrast", isOn: option("contrast", \.contrast))
                ForEach(imports, id: \.self) { url in imported(url) }
            }
            ThemedSection(title: "Add extensions",
                          footer: "Open an extension’s page in a store, then tap Add to Heliosum. Extensions run in regular tabs only, and some need features iPhone does not have. Changes reload tabs and discard form edits.") {
                ForEach(Self.stores, id: \.name) { store in
                    RowButton(title: store.name, icon: "bag") {
                        browser.newTab(false, request: URLRequest(url: store.url))
                        dismiss()
                    }
                }
                RowButton(title: "Import from Files", icon: "square.and.arrow.down") { importing = true }
            }
            ThemedSection(footer: "Closes tabs and removes history, cookies and site data. Bookmarks are kept.") {
                RowButton(title: "Delete Browsing Data", icon: "trash", destructive: true, action: askToClear)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.packages) { result in
            Task {
                do { candidate = try await ExtensionFile.review(result.get()) }
                catch { Self.report(error) }
            }
        }
        .sheet(item: $candidate) { item in
            ExtensionReview(file: item) { result in
                candidate = nil
                switch result {
                case .success(true):
                    changed = true
                    dismiss()
                case .success(false): break
                case .failure(let error): Self.report(error)
                }
            }
        }
    }

    private func choose(_ kind: Theme.Kind) {
        guard kind != look else { return }
        Reveal.run(from: spots[kind.id], theme: .of(kind)) { look = kind }
    }

    /// The colors Material can be built from.
    private var swatches: some View {
        HStack(spacing: 0) {
            ForEach(Tint.allCases) { choice in
                let on = choice == tint
                Button {
                    guard !on else { return }
                    Reveal.run(from: spots[choice.id], theme: choice.theme) { tint = choice }
                } label: {
                    Cookie(depth: on ? 0.09 : 0, turn: on ? .pi / 4 : 0).fill(choice.theme.accent).frame(width: 36, height: 36)
                        .overlay {
                            if on { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(choice.theme.onAccent) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel(choice.name).accessibilityAddTraits(on ? .isSelected : [])
                .onGeometryChange(for: CGPoint.self) { area in
                    let frame = area.frame(in: .global)
                    return CGPoint(x: frame.midX, y: frame.midY)
                } action: { spots[choice.id] = $0 }
            }
        }.sensoryFeedback(.selection, trigger: tint)
    }

    private var imports: [URL] {
        browser.addons.names.keys.filter { !removed.contains($0) }.sorted { $0.path < $1.path }
    }

    private func imported(_ url: URL) -> some View {
        HStack(spacing: 4) {
            Text(browser.addons.names[url] ?? url.lastPathComponent)
            Spacer(minLength: 8)
            if let context = browser.addons.contexts[url.deletingPathExtension().lastPathComponent],
               context.optionsPageURL != nil {
                Button("Options") { browser.showOptions(of: context) }.buttonStyle(ActionStyle(prominent: false))
            }
            Button("Remove") {
                do {
                    try FileManager.default.removeItem(at: url)
                    removed.insert(url)
                    changed = true
                } catch { Self.report(error) }
            }.buttonStyle(ActionStyle(prominent: false, destructive: true))
        }
    }

    private static func report(_ error: Error) {
        Dialog(title: "Extension error", message: error.localizedDescription).show()
    }

    private func askToClear() {
        Dialog(title: "Delete browsing data?", message: "This closes all tabs and removes history, cookies and site data.",
               confirm: "Delete", cancel: "Cancel", destructive: true).show { answer in
            guard answer != nil else { return }
            let refresh = changed
            changed = false
            dismiss()
            Sparks.shared.fireEverywhere()
            Task {
                await browser.clearData()
                if refresh { reload() }
            }
        }
    }
}

/// A small drawing of the browser in a theme.
private struct ThemePreview: View {
    let theme: Theme
    let selected: Bool
    @Environment(\.theme) private var current

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 12)
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: theme.tileRadius / 4).fill(theme.tile).frame(width: 11, height: 11)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Circle().fill(theme.accent).frame(width: 7, height: 7)
                    RoundedRectangle(cornerRadius: theme.radius / 4).fill(theme.field)
                        .overlay { RoundedRectangle(cornerRadius: theme.radius / 4).strokeBorder(theme.outline, lineWidth: 0.5) }
                        .frame(height: 13)
                }
                .padding(.horizontal, 6).padding(.vertical, 6)
                .background(theme.docked ? theme.bar : .clear)
            }
            .frame(maxWidth: .infinity).frame(height: 92).background(theme.page).clipShape(frame)
            .overlay { frame.strokeBorder(selected ? current.accent : current.outline, lineWidth: selected ? 2.5 : 1) }
            Text(theme.kind.name).font(current.font(.caption2, selected ? .semibold : .regular))
                .foregroundStyle(selected ? current.text : current.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }.contentShape(Rectangle())
    }
}

private struct PageRow: View {
    let icon: UIImage?
    let title: String
    let url: String
    @Environment(\.theme) private var theme
    private var badge: CGFloat { theme.kind == .helium || theme.kind == .glass ? 20 : 40 }

    var body: some View {
        HStack(spacing: 12) {
            SiteIcon(image: icon, url: url, size: 20)
                .frame(width: badge, height: badge)
                .background(theme.kind == .helium || theme.kind == .glass ? .clear : theme.tile,
                            in: RoundedRectangle(cornerRadius: theme.kind == .nothing ? 20 : 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(theme.font(.subheadline)).foregroundStyle(theme.text).lineLimit(1)
                if let host = Address(url)?.host {
                    Text(host).font(theme.label(.caption)).foregroundStyle(theme.secondary).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 0)
        }.frame(minHeight: 36).contentShape(Rectangle())
    }
}
