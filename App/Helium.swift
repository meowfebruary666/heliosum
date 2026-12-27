import SwiftUI
import WebKit

@main
struct HeliumApp: App {
    var body: some Scene { WindowGroup { BrowserScreen() } }
}

struct WebSurface: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

enum Panel: String, Identifiable {
    case tabs = "Tabs", bookmarks = "Bookmarks", history = "History", settings = "Settings"
    var id: String { rawValue }
}

struct BrowserScreen: View {
    @StateObject private var browser = Browser()
    @Environment(\.scenePhase) private var phase
    @State private var draft = ""
    @State private var panel: Panel?
    @State private var editing = false
    @FocusState private var focused: Bool
    @State private var revision = 0

    var body: some View {
        VStack(spacing: 0) {
            if browser.preparing {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let web = browser.web {
                ZStack {
                    WebSurface(view: web).id(browser.tab.id)
                    if browser.url == nil && !web.isLoading {
                        startPage
                    }
                }
                VStack(spacing: 0) {
                    if web.isLoading { ProgressView(value: web.estimatedProgress).frame(height: 2) }
                    addressBar(web)
                    if !editing { toolbar(web) }
                }
                .background(.bar)
            }
        }
        .tint(browser.tab.private ? .purple : .indigo)
        .overlay {
            if phase != .active && browser.tab.private {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay(Label("Private", systemImage: "lock.fill"))
            }
        }
        .task(id: revision) { await browser.prepare() }
        .sheet(item: $panel) { item in
            BrowserPanel(browser: browser, panel: item) { revision += 1 }
        }
        .sheet(item: $browser.article) { Reader(article: $0) }
        .sheet(item: $browser.download) { file in
            VStack(spacing: 24) {
                Image(systemName: "arrow.down.doc.fill").font(.largeTitle)
                Text(file.url.lastPathComponent).font(.headline)
                ShareLink(item: file.url) { Label("Save or share", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderedProminent)
                Button("Discard", role: .destructive) { browser.download = nil }
            }.padding().presentationDetents([.medium]).onDisappear { file.remove() }
        }
        .alert("Helium", isPresented: Binding(get: { browser.message != nil },
                                              set: { if !$0 { browser.message = nil } })) {
            Button("OK") { browser.message = nil }
        } message: { Text(browser.message ?? "") }
    }

    private var startPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Image(systemName: browser.tab.private ? "lock.shield.fill" : "atom")
                        .foregroundStyle(.tint)
                    Text(browser.tab.private ? "Private" : "Helium").fontDesign(.rounded)
                }.font(.largeTitle.bold()).padding(.top, 44)
                if browser.tab.private {
                    Text("Close all private tabs to clear this session. Saved files remain.")
                        .foregroundStyle(.secondary)
                }
                Text("Search shortcuts").font(.headline)
                HStack(spacing: 10) {
                    ForEach(["!w", "!gh", "!yt", "!g"], id: \.self) { bang in
                        Button {
                            draft = bang + " "
                            editing = true
                        } label: {
                            Text(bang).font(.title3.monospaced().bold()).frame(maxWidth: .infinity, minHeight: 60)
                                .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                }
                if !browser.session.bookmarks.isEmpty && !browser.tab.private {
                    Text("Favorites").font(.headline)
                    ForEach(browser.session.bookmarks.prefix(8)) { page in
                        Button { browser.go(page.url) } label: {
                            Label(page.label, systemImage: "bookmark.fill").lineLimit(1)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }.background(Color(uiColor: .systemBackground)).scrollDismissesKeyboard(.immediately)
    }

    private func pageMenu(_ web: BrowserTab) -> some View {
        Menu {
            Button("Reader", systemImage: "doc.plaintext") { Task { await browser.readArticle() } }
                .disabled(web.url == nil)
            Button(web.desktop ? "Request Mobile Site" : "Request Desktop Site", systemImage: "desktopcomputer") {
                web.desktop.toggle()
                web.reload()
            }.disabled(web.url == nil)
            Button("Find on Page", systemImage: "magnifyingglass") {
                web.findInteraction?.presentFindNavigator(showingReplace: false)
            }
            Button("Zoom In", systemImage: "plus.magnifyingglass") { web.pageZoom = min(web.pageZoom + 0.1, 3) }
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { web.pageZoom = max(web.pageZoom - 0.1, 0.5) }
            Button("Reset Zoom") { web.pageZoom = 1 }
            Button("New Tab", systemImage: "plus") { browser.newTab(false) }
            Button("New Private Tab", systemImage: "lock") { browser.newTab(true) }
            if !browser.tab.private {
                ForEach(browser.addons.contexts.keys.sorted(), id: \.self) { key in
                    if let context = browser.addons.contexts[key], context.action(for: browser.web) != nil {
                        Button(context.webExtension.displayName ?? key, systemImage: "puzzlepiece") {
                            context.performAction(for: browser.web)
                        }
                    }
                }
            }
            Button("Settings & Extensions", systemImage: "puzzlepiece.extension") { panel = .settings }
        } label: { Label("Page menu", systemImage: "ellipsis.circle") }
    }

    private func addressBar(_ web: BrowserTab) -> some View {
        HStack {
            HStack(spacing: 12) {
                if editing {
                    TextField("Search or enter address", text: $draft)
                        .focused($focused).onAppear { focused = true }
                        .onChange(of: focused) { _, value in if !value { editing = false } }.keyboardType(.webSearch).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().submitLabel(.go)
                        .onSubmit { editing = false; browser.go(draft) }
                    Button("Clear", systemImage: "xmark.circle.fill") { draft = "" }
                } else {
                    pageMenu(web)
                    Button {
                        draft = browser.url?.absoluteString ?? ""
                        editing = true
                    } label: {
                        HStack(spacing: 5) {
                            if browser.tab.private { Image(systemName: "lock.shield") }
                            if browser.url?.scheme == "http" { Text("Not Secure").foregroundStyle(.red).font(.caption) }
                            Text(browser.url?.host ?? "Search or enter address").lineLimit(1).truncationMode(.middle)
                        }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.foregroundStyle(.primary)
                    Button(web.isLoading ? "Stop" : "Reload", systemImage: web.isLoading ? "xmark" : "arrow.clockwise") {
                        if web.isLoading { web.stopLoading() } else { web.reload() }
                    }.disabled(browser.url == nil && !web.isLoading)
                }
            }
            .labelStyle(.iconOnly).padding(.horizontal, 14).frame(minHeight: 46)
            .modifier(AddressSurface())
            if editing { Button("Cancel") { focused = false; editing = false } }
        }.padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func toolbar(_ web: WKWebView) -> some View {
        HStack {
            Button("Back", systemImage: "chevron.left") { web.goBack() }.disabled(!web.canGoBack)
            Spacer()
            Button("Forward", systemImage: "chevron.right") { web.goForward() }.disabled(!web.canGoForward)
            Spacer()
            if let url = browser.url {
                ShareLink(item: url)
            } else {
                Button("New Tab", systemImage: "plus") { browser.newTab(browser.tab.private) }
            }
            Spacer()
            Menu {
                if !browser.tab.private && !browser.tab.url.isEmpty {
                    if browser.session.bookmarks.contains(where: { $0.url == browser.tab.url }) {
                        Button("Remove Bookmark", systemImage: "bookmark.slash") {
                            browser.send(["op":"remove","url":browser.tab.url])
                        }
                    } else {
                        Button("Add Bookmark", systemImage: "bookmark") { browser.send(["op":"bookmark"]) }
                    }
                }
                Button("Bookmarks", systemImage: "book") { panel = .bookmarks }
                Button("History", systemImage: "clock") { panel = .history }
            } label: { Label("Library", systemImage: "book") }
            Spacer()
            Button { panel = .tabs } label: {
                Text("\(browser.session.tabs.count)").font(.caption.bold()).frame(width: 26, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(lineWidth: 1.8))
            }.accessibilityLabel("Tabs, \(browser.session.tabs.count)")
        }.labelStyle(.iconOnly).font(.title3).padding(.horizontal, 25).frame(minHeight: 46)
    }
}


private struct AddressSurface: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
    }
}
