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
    @State private var showPrivate = false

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
            .toolbar { Button("Done") { dismiss() } }
        }
        .onAppear { showPrivate = browser.tab.private }
        .onDisappear { if changed { reload() } }
    }

    private var tabs: some View {
        VStack {
            Picker("Tab group", selection: $showPrivate) {
                Text("Regular").tag(false)
                Text("Private").tag(true)
            }.pickerStyle(.segmented).padding(.horizontal)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 146))], spacing: 14) {
                    ForEach(browser.session.tabs.filter { $0.private == showPrivate }) { tab in
                        VStack(alignment: .leading) {
                            HStack {
                                Image(systemName: showPrivate ? "lock.shield" : "globe")
                                Spacer()
                                Button("Close tab", systemImage: "xmark.circle.fill") {
                                    browser.change(["op":"close","id":tab.id])
                                }.labelStyle(.iconOnly).foregroundStyle(.secondary)
                            }
                            Button {
                                browser.change(["op":"select","id":tab.id])
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(tab.label).font(.headline).lineLimit(2)
                                    Text(URL(string: tab.url)?.host ?? "Helium")
                                        .foregroundStyle(.secondary).font(.caption).lineLimit(1)
                                }.frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
                                    .contentShape(Rectangle())
                            }.foregroundStyle(.primary)
                        }
                        .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 18))
                        .overlay {
                            if browser.tab.id == tab.id {
                                RoundedRectangle(cornerRadius: 18).stroke(.tint, lineWidth: 2)
                            }
                        }
                    }
                }.padding()
            }
            if showPrivate && browser.privateCount > 0 {
                Button("Close All Private Tabs", role: .destructive) {
                    browser.change(["op":"closePrivate"])
                    dismiss()
                }
            }
            Button {
                browser.newTab(showPrivate)
                dismiss()
            } label: {
                Label(showPrivate ? "New Private Tab" : "New Tab", systemImage: "plus")
            }.buttonStyle(.borderedProminent).padding()
        }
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
                    VStack(alignment: .leading) {
                        Text(page.label).lineLimit(1)
                        Text(page.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.swipeActions {
                    if panel == .bookmarks {
                        Button("Remove", role: .destructive) { browser.send(["op":"remove","url":page.url]) }
                    }
                }
            }
            if panel == .history && !pages.isEmpty {
                Button("Clear History", role: .destructive) { browser.send(["op":"clearHistory"]) }
            }
        }
        .searchable(text: $query)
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
            Picker("Search engine", selection: Binding(get: { browser.session.engine }, set: { name in
                browser.send(["op":"engine","name":name])
            })) {
                ForEach(["DuckDuckGo", "Brave", "Google"], id: \.self) { Text($0) }
            }
            Toggle("Block common trackers", isOn: option("blocker", \.blocker))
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
                Text("Web extensions")
            } footer: {
                Text("Bundled extensions can read and change all sites in regular tabs. Changes reload tabs and discard form edits.")
            }
            Section {
                Button("Clear Browsing Data", role: .destructive) { confirmClear = true }
            } footer: { Text("Closes tabs and removes history, cookies and site data. Bookmarks are kept.") }
        }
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
        .confirmationDialog("Close all tabs and clear browsing data?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear Data", role: .destructive) {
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
