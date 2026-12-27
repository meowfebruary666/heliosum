import SwiftUI
import UniformTypeIdentifiers

struct BrowserPanel: View {
    @ObservedObject var browser: Browser
    let panel: Panel
    let reload: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage(Theme.storage) private var look = Theme.Kind.helium
    @AppStorage(PageFont.storage) private var pageFont = true
    @State private var query = ""
    @State private var changed = false
    @State private var confirmClear = false
    @State private var importing = false
    @State private var candidate: ExtensionFile?
    @State private var importError: String?
    @State private var removed = Set<URL>()

    var body: some View {
        NavigationStack {
            Group {
                switch panel {
                case .history, .bookmarks: library
                case .settings: settings
                }
            }
            .navigationTitle(panel.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .toolbarBackground(theme.sheet, for: .navigationBar)
        }
        .tint(theme.accent)
        .onDisappear { if changed { reload() } }
    }

    private var library: some View {
        let pages = panel == .history ? browser.session.history : browser.session.bookmarks
        let matches = pages.filter {
            query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) || $0.url.localizedCaseInsensitiveContains(query)
        }
        return List {
            ForEach(matches) { page in
                Button {
                    browser.go(page.url)
                    dismiss()
                } label: {
                    PageRow(icon: browser.icon(page.url), title: page.label, url: page.url)
                }
                .listRowBackground(Color.clear)
                .swipeActions {
                    if panel == .bookmarks {
                        Button("Remove", role: .destructive) { browser.send(["op":"remove","url":page.url]) }
                    }
                }
            }
            if panel == .history && !pages.isEmpty {
                Button("Clear History", role: .destructive) { browser.send(["op":"clearHistory"]) }
                    .foregroundStyle(theme.error).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain).modifier(SheetStyle())
        .searchable(text: $query, prompt: panel == .history ? "Search history" : "Search bookmarks")
        .overlay {
            if matches.isEmpty { ContentUnavailableView("No items", systemImage: "tray") }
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
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(Theme.Kind.allCases) { kind in
                        Button { look = kind } label: { ThemePreview(theme: .of(kind), selected: look == kind) }
                            .buttonStyle(PressStyle()).accessibilityLabel(kind.name)
                            .accessibilityAddTraits(look == kind ? .isSelected : [])
                    }
                }.padding(.vertical, 6)
                Toggle("Use theme font on websites", isOn: $pageFont)
            } header: {
                Text("Theme")
            } footer: {
                Text("The Helium theme keeps each website’s own font. Code and icons always do.")
            }
            .listRowBackground(theme.row).sensoryFeedback(.selection, trigger: look)
            Section("Search engine") {
                Picker("Used in the address bar", selection: Binding(get: { browser.session.engine }, set: { name in
                    browser.send(["op":"engine","name":name])
                })) {
                    ForEach(["DuckDuckGo", "Brave", "Google"], id: \.self) { Text($0) }
                }
            }.listRowBackground(theme.row)
            Section("Privacy and security") {
                Toggle("Block common trackers", isOn: option("blocker", \.blocker))
            }.listRowBackground(theme.row)
            Section {
                if #available(iOS 18.6, *) {
                    Toggle("uBlock Origin Lite", isOn: option("ublock", \.ublock))
                }
                Toggle("Reading Focus", isOn: option("focus", \.focus))
                Toggle("High Contrast", isOn: option("contrast", \.contrast))
                ForEach(browser.addons.names.keys.sorted(by: { $0.path < $1.path }), id: \.self) { url in
                    if !removed.contains(url) {
                        HStack {
                            Text(browser.addons.names[url] ?? url.lastPathComponent)
                            Spacer()
                            if let context = browser.addons.contexts[url.deletingPathExtension().lastPathComponent],
                               context.optionsPageURL != nil {
                                Button("Options") { browser.showOptions(of: context) }.buttonStyle(.borderless)
                            }
                            Button("Remove", role: .destructive) {
                                do {
                                    try FileManager.default.removeItem(at: url)
                                    removed.insert(url)
                                    changed = true
                                } catch { importError = error.localizedDescription }
                            }.buttonStyle(.borderless)
                        }
                    }
                }
                ForEach(Self.stores, id: \.name) { store in
                    Button(store.name, systemImage: "bag") {
                        browser.newTab(false, request: URLRequest(url: store.url))
                        dismiss()
                    }
                }
                Button("Import from Files", systemImage: "square.and.arrow.down") { importing = true }
            } header: {
                Text("Extensions")
            } footer: {
                Text("Open an extension’s page in a store, then tap Add to Helium. Extensions run in regular tabs only, and some need features iPhone does not have. Changes reload tabs and discard form edits.")
            }.listRowBackground(theme.row)
            Section {
                Button("Delete Browsing Data", role: .destructive) { confirmClear = true }.foregroundStyle(theme.error)
            } footer: { Text("Closes tabs and removes history, cookies and site data. Bookmarks are kept.") }
                .listRowBackground(theme.row)
        }
        .modifier(SheetStyle())
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.packages) { result in
            Task {
                do { candidate = try await ExtensionFile.review(result.get()) }
                catch { importError = error.localizedDescription }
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
                case .failure(let error): importError = error.localizedDescription
                }
            }
        }
        .alert("Extension error", isPresented: Binding(get: { importError != nil },
            set: { if !$0 { importError = nil } })) { Button("OK") {} } message: { Text(importError ?? "") }
        .confirmationDialog("Close all tabs and delete browsing data?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete Data", role: .destructive) {
                let refresh = changed
                changed = false
                dismiss()
                Task {
                    await browser.clearData()
                    if refresh { reload() }
                }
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

    var body: some View {
        HStack(spacing: 12) {
            SiteIcon(image: icon, url: url, size: 20)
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
