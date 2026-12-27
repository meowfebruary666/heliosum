import SwiftUI
import WebKit

@main
struct HeliumApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() { Theme.registerFonts() }

    var body: some Scene { WindowGroup { BrowserScreen() } }
}

enum Panel: String, Identifiable {
    case bookmarks = "Bookmarks", history = "History", settings = "Settings"
    var id: String { rawValue }
}

struct BrowserScreen: View {
    @StateObject private var browser = Browser()
    @ObservedObject private var launch = Launch.shared
    @AppStorage(Theme.storage) private var look = Theme.Kind.helium
    @AppStorage(PageFont.storage) private var pageFont = true
    @Environment(\.scenePhase) private var phase
    @State private var panel: Panel?
    @State private var draft = ""
    @State private var editing = false
    @State private var minimized = false
    @State private var overview = false
    @State private var revision = 0
    @State private var candidate: ExtensionFile?

    private var theme: Theme { .of(look) }

    var body: some View {
        ZStack(alignment: .bottom) {
            theme.page.ignoresSafeArea()
            if browser.preparing {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let web = browser.web {
                page(web).accessibilityHidden(overview)
                BottomBar(browser: browser, web: web, draft: $draft, editing: $editing, minimized: $minimized,
                          panel: $panel) { showTabs() }
                    .accessibilityHidden(overview)
                if overview {
                    TabOverview(browser: browser, shown: $overview)
                        .transition(.scale(scale: 1.08).combined(with: .opacity)).zIndex(1)
                }
            }
        }
        .tint(theme.accent)
        .preferredColorScheme(browser.tab.private ? .dark : nil)
        .overlay {
            // Hides incognito pages in the app switcher.
            if phase != .active && browser.privateCount > 0 && (browser.tab.private || overview) {
                theme.page.ignoresSafeArea()
                    .overlay(Label("Incognito", systemImage: "sunglasses.fill").foregroundStyle(theme.text))
            }
        }
        .onChange(of: browser.tab.id) {
            editing = false
            minimized = false
        }
        .onChange(of: browser.web?.isLoading) { _, loading in
            if loading == true { withAnimation(.snappy) { minimized = false } }
        }
        .onChange(of: look) { browser.applyPageFont() }
        .onChange(of: pageFont) { browser.applyPageFont() }
        .onChange(of: launch.request) { serve() }
        .onChange(of: browser.preparing) { serve() }
        .sensoryFeedback(.selection, trigger: browser.tab.id)
        .sensoryFeedback(.impact(weight: .light), trigger: overview)
        .sensoryFeedback(.success, trigger: browser.session.bookmarks.count)
        .task(id: revision) { await browser.prepare() }
        .sheet(item: $panel) { item in
            BrowserPanel(browser: browser, panel: item) { revision += 1 }
        }
        .sheet(item: $browser.article) { Reader(article: $0) }
        .sheet(item: $candidate) { file in
            ExtensionReview(file: file) { result in
                candidate = nil
                switch result {
                case .success(true): revision += 1
                case .success(false): break
                case .failure(let error): browser.message = error.localizedDescription
                }
            }
        }
        .sheet(item: $browser.download) { file in
            VStack(spacing: 24) {
                Image(systemName: "arrow.down.to.line").font(.largeTitle).foregroundStyle(theme.accent)
                Text(file.url.lastPathComponent).font(theme.font(.headline, .semibold))
                ShareLink(item: file.url) {
                    Label("Save or share", systemImage: "square.and.arrow.up").foregroundStyle(theme.onAccent)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: theme.radius))
                Button("Discard", role: .destructive) { browser.download = nil }
            }.padding().presentationDetents([.medium]).tint(theme.accent).onDisappear { file.remove() }
        }
        .alert("Helium", isPresented: Binding(get: { browser.message != nil },
                                              set: { if !$0 { browser.message = nil } })) {
            Button("OK") { browser.message = nil }
        } message: { Text(browser.message ?? "") }
        .environment(\.theme, theme)
    }

    private func page(_ web: BrowserTab) -> some View {
        ZStack {
            WebSurface(web: web, inset: theme.inset) { small in
                if small != minimized { withAnimation(.snappy) { minimized = small } }
            }
            .ignoresSafeArea()
            // Keeps the clock readable over the page.
            Color.clear.frame(maxHeight: .infinity).overlay(alignment: .top) { statusBar }.allowsHitTesting(false)
            Group {
                if editing {
                    SearchPage(browser: browser, draft: draft) { target in
                        editing = false
                        browser.go(target)
                    }
                } else if browser.url == nil && !web.isLoading {
                    if browser.tab.private { IncognitoPage() } else { NewTabPage(browser: browser) { browser.go($0) } }
                }
            }.safeAreaPadding(.bottom, theme.inset)
            if !editing, !browser.tab.private, let store = Store(browser.url) {
                StoreButton(store: store, installed: browser.addons.contexts[store.id] != nil,
                            found: { candidate = $0 }, failed: { browser.message = $0 })
                    .id(store.id).padding(.bottom, theme.inset + 12)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    @ViewBuilder private var statusBar: some View {
        if theme.kind == .glass {
            Color.clear.frame(height: 0).background(.ultraThinMaterial, ignoresSafeAreaEdges: .top)
        } else {
            Color.clear.frame(height: 0).background(theme.bar, ignoresSafeAreaEdges: .top)
        }
    }

    private func showTabs() {
        editing = false
        browser.capture()
        withAnimation(.snappy) { overview = true }
    }

    /// Carries out a request from outside the app once the tabs are ready.
    private func serve() {
        guard !browser.preparing, let request = launch.request else { return }
        launch.request = nil
        panel = nil
        overview = false
        switch request {
        case .tab: browser.newTab(false)
        case .incognito: browser.newTab(true)
        case .search(let text):
            if !browser.tab.url.isEmpty || browser.tab.private { browser.newTab(false) }
            browser.go(text)
        }
    }
}
