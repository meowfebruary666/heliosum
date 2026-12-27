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
    @StateObject private var browser: Browser
    @Environment(\.scenePhase) private var phase
    @State private var panel: Panel?
    @State private var editing = false
    @State private var revision = 0

    init(browser: @autoclosure @escaping () -> Browser = Browser()) {
        _browser = StateObject(wrappedValue: browser())
    }

    var body: some View {
        VStack(spacing: Metrics.padding) {
            if browser.preparing {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let web = browser.web {
                VStack(spacing: Metrics.padding) {
                    TabStrip(browser: browser) { panel = .tabs }
                    Toolbar(browser: browser, web: web, editing: $editing, panel: $panel)
                }
                .padding(.horizontal, 6).padding(.top, 2)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .zIndex(1)
                page(web)
            }
        }
        .background(Palette.frame.ignoresSafeArea())
        .tint(Palette.accent)
        .preferredColorScheme(browser.tab.private ? .dark : nil)
        .overlay {
            if phase != .active && browser.tab.private {
                Palette.frame.ignoresSafeArea()
                    .overlay(Label("Incognito", systemImage: "sunglasses.fill").foregroundStyle(Palette.text))
            }
        }
        .onChange(of: browser.tab.id) { editing = false }
        .task(id: revision) { await browser.prepare() }
        .sheet(item: $panel) { item in
            BrowserPanel(browser: browser, panel: item) { revision += 1 }
        }
        .sheet(item: $browser.article) { Reader(article: $0) }
        .sheet(item: $browser.download) { file in
            VStack(spacing: 24) {
                Image(systemName: "arrow.down.to.line").font(.largeTitle).foregroundStyle(Palette.accent)
                Text(file.url.lastPathComponent).font(.headline)
                ShareLink(item: file.url) { Label("Save or share", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: Metrics.radius))
                Button("Discard", role: .destructive) { browser.download = nil }
            }.padding().presentationDetents([.medium]).tint(Palette.accent).onDisappear { file.remove() }
        }
        .alert("Helium", isPresented: Binding(get: { browser.message != nil },
                                              set: { if !$0 { browser.message = nil } })) {
            Button("OK") { browser.message = nil }
        } message: { Text(browser.message ?? "") }
    }

    /// The page sits in a rounded frame, slightly inset from the window, like Helium's rounded frame.
    private func page(_ web: BrowserTab) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Metrics.radius, topTrailingRadius: Metrics.radius)
        return ZStack {
            WebSurface(view: web).id(browser.tab.id)
            if browser.url == nil && !web.isLoading {
                if browser.tab.private { IncognitoPage() } else { NewTabPage(browser: browser) { panel = .settings } }
            }
            if editing {
                Color.clear.contentShape(Rectangle()).onTapGesture { editing = false }
                    .accessibilityLabel("Dismiss").accessibilityAddTraits(.isButton)
            }
        }
        .clipShape(shape)
        .overlay { shape.stroke(Palette.outline, lineWidth: 1).allowsHitTesting(false) }
        .padding(.horizontal, Metrics.frameInset)
        .ignoresSafeArea(.all, edges: .bottom)
    }
}
