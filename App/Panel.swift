import SwiftUI
import UniformTypeIdentifiers

struct BrowserPanel: View {
    @ObservedObject var browser: Browser
    let panel: Panel
    let reload: () -> Void
    @Environment(\.dismiss) private var dismiss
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
                case .tabs: tabs
                case .history, .bookmarks: library
                case .settings: settings
                }
            }
            .navigationTitle(panel.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .toolbarBackground(Palette.frame, for: .navigationBar)
        }
        .tint(Palette.accent)
        .onDisappear { if changed { reload() } }
    }

    private var tabs: some View {
        List {
            ForEach([false, true], id: \.self) { incognito in
                let tabs = browser.session.tabs.filter {
                    $0.private == incognito && (query.isEmpty || $0.label.localizedCaseInsensitiveContains(query)
                        || $0.url.localizedCaseInsensitiveContains(query))
                }
                if !tabs.isEmpty {
                    Section(incognito ? "Incognito Tabs" : "Open Tabs") {
                        ForEach(tabs) { tab in
                            HStack {
                                Button {
                                    browser.change(["op":"select","id":tab.id])
                                    dismiss()
                                } label: {
                                    PageRow(icon: browser.icon(tab.url), title: tab.label, url: tab.url)
                                }.accessibilityAddTraits(tab.id == browser.tab.id ? .isSelected : [])
                                Button("Close Tab", systemImage: "xmark") {
                                    browser.change(["op":"close","id":tab.id])
                                }
                                .labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.secondary).frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(tab.id == browser.tab.id ? Palette.field : Color.clear)
                        }
                        if incognito {
                            Button("Close Incognito Tabs", role: .destructive) {
                                browser.change(["op":"closePrivate"])
                            }.foregroundStyle(Palette.error).listRowBackground(Color.clear)
                        }
                    }
                }
            }
        }
        .listStyle(.plain).heliumSheet()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tabs")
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
                    .foregroundStyle(Palette.error).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain).heliumSheet()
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

    private var settings: some View {
        Form {
            Section("Search engine") {
                Picker("Used in the address bar", selection: Binding(get: { browser.session.engine }, set: { name in
                    browser.send(["op":"engine","name":name])
                })) {
                    ForEach(["DuckDuckGo", "Brave", "Google"], id: \.self) { Text($0) }
                }
            }.listRowBackground(Palette.field)
            Section("Privacy and security") {
                Toggle("Block common trackers", isOn: option("blocker", \.blocker))
            }.listRowBackground(Palette.field)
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
                            Button("Remove", role: .destructive) {
                                do {
                                    try FileManager.default.removeItem(at: url)
                                    removed.insert(url)
                                    changed = true
                                } catch { importError = error.localizedDescription }
                            }
                        }
                    }
                }
                Button("Import Extension ZIP", systemImage: "square.and.arrow.down") { importing = true }
            } header: {
                Text("Extensions")
            } footer: {
                Text("Bundled extensions can read and change all sites in regular tabs. Changes reload tabs and discard form edits.")
            }.listRowBackground(Palette.field)
            Section {
                Button("Delete Browsing Data", role: .destructive) { confirmClear = true }.foregroundStyle(Palette.error)
            } footer: { Text("Closes tabs and removes history, cookies and site data. Bookmarks are kept.") }
                .listRowBackground(Palette.field)
        }
        .heliumSheet()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip]) { result in
            Task {
                do { candidate = try await ExtensionFile.review(result.get()) }
                catch { importError = error.localizedDescription }
            }
        }
        .sheet(item: $candidate) { item in
            NavigationStack {
                List {
                    Section("Requested access") {
                        Text("Install only extensions you trust. They can read and modify matching pages.")
                        ForEach(item.permissions, id: \.self) { Text(verbatim: $0).font(.body.monospaced()) }
                    }
                }
                .navigationTitle(item.name)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { candidate = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Install") {
                            candidate = nil
                            do {
                                try item.install()
                                changed = true
                                dismiss()
                            } catch { importError = error.localizedDescription }
                        }
                    }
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

private struct PageRow: View {
    let icon: UIImage?
    let title: String
    let url: String
    var body: some View {
        HStack(spacing: 12) {
            SiteIcon(image: icon, url: url, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(Palette.text).lineLimit(1)
                if let host = Address(url)?.host {
                    Text(host).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 0)
        }.frame(minHeight: 36).contentShape(Rectangle())
    }
}
