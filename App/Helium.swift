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
    @AppStorage(Tint.storage) private var tint = Tint.purple
    @AppStorage(PageFont.storage) private var pageFont = true
    @Environment(\.scenePhase) private var phase
    @State private var panel: Panel?
    @State private var draft = ""
    @State private var editing = false
    @State private var stage = Stage()
    @State private var overview = false
    /// How far the page was pulled up when the overview opened.
    @State private var lifted: CGFloat = 0
    @State private var revision = 0
    @State private var candidate: ExtensionFile?
    @State private var menu: BarMenu?
    @State private var intro = Motion.on

    private var theme: Theme { look == .material ? tint.theme : .of(look) }

    var body: some View {
        ZStack(alignment: .bottom) {
            theme.page.ignoresSafeArea()
            if browser.preparing {
                Spinner().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let web = browser.web {
                page(web).accessibilityHidden(overview || menu != nil)
                BottomBar(browser: browser, web: web, stage: stage, draft: $draft, editing: $editing,
                          menu: $menu, content: menus)
                    .accessibilityHidden(overview || menu != nil)
                if let menu {
                    MenuLayer(browser: browser, menu: menu, content: menus) { self.menu = nil }
                        .transition(.modifier(active: MenuPose(amount: 0), identity: MenuPose(amount: 1)))
                }
                if overview {
                    TabOverview(browser: browser, shown: $overview, pull: lifted)
                        .transition(Motion.on ? AnyTransition.opacity : AnyTransition.scale(scale: 1.08).combined(with: .opacity)).zIndex(1)
                }
            }
            SparkLayer().zIndex(2)
            if intro { Intro { intro = false }.zIndex(3) }
        }
        .animation(theme.move, value: menu)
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
            stage.collapse = 0
            menu = nil
        }
        .onChange(of: browser.web?.isLoading) { _, loading in
            if loading == true { withAnimation(theme.move) { stage.collapse = 0 } }
        }
        .onChange(of: overview) {
            if overview { return }
            stage.pull = 0
            withAnimation(theme.move) { stage.away = 0 }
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
                    Label("Save or share", systemImage: "square.and.arrow.up")
                }.buttonStyle(ActionStyle())
                Button("Discard") { browser.download = nil }.buttonStyle(ActionStyle(prominent: false, destructive: true))
            }
            .foregroundStyle(theme.text).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.sheet.ignoresSafeArea())
            .presentationDetents([.medium]).presentationCornerRadius(theme.kind == .glass ? nil : theme.kind == .helium ? 16 : 28)
            .tint(theme.accent).onDisappear { file.remove() }
        }
        .onChange(of: browser.message, initial: true) { report() }
        .environment(\.theme, theme)
    }

    private func page(_ web: BrowserTab) -> some View {
        PageStage(browser: browser, web: web, stage: stage) {
            ZStack {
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
    }

    private var menus: MenuContent {
        MenuContent(browser: browser, show: { panel = $0 }, overview: showTabs)
    }

    private func report() {
        guard let message = browser.message else { return }
        browser.message = nil
        Dialog(title: "Heliosum", message: message).show()
    }

    private func showTabs() {
        editing = false
        // The overview starts from the picture of the page.
        browser.capture {
            // That picture looks like the page it covers, so nothing has to fade.
            let covered = Motion.on && browser.previews[browser.tab.id] != nil
            lifted = stage.pull
            withAnimation(covered ? nil : theme.move) {
                overview = true
            } completion: {
                // Out of sight, the page goes back to its place.
                guard overview else { return }
                stage.pull = 0
                stage.away = 1
            }
        }
    }

    /// Carries out a request from outside the app once the tabs are ready.
    private func serve() {
        guard !browser.preparing, let request = launch.request else { return }
        launch.request = nil
        menu = nil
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
