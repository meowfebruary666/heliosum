import SwiftUI
import WebKit

/// Safari's compact layout: Back, the address and a menu in one row at the bottom.
/// It shrinks while reading. Swipe sideways to change tabs, or up to see all of them.
struct BottomBar: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    @Binding var draft: String
    @Binding var editing: Bool
    @Binding var minimized: Bool
    @Binding var panel: Panel?
    let overview: () -> Void
    @Environment(\.theme) private var theme
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag: CGFloat = 0

    private var small: Bool { minimized && !editing }

    var body: some View {
        SurfaceGroup {
            HStack(spacing: theme.docked ? 2 : 8) {
                if !small && !editing { navigation }
                address
                if !small && !editing { menu }
                if editing {
                    Button("Cancel", systemImage: "xmark") { editing = false }.buttonStyle(IconStyle(icon: BarIcon()))
                }
            }.buttonStyle(PressStyle())
        }
        // Menu icons are the color of their text.
        .tint(theme.text)
        .frame(maxWidth: 640)
        .padding(.horizontal, theme.docked ? 8 : 16)
        .padding(.top, 6)
        .padding(.bottom, theme.docked || editing ? 6 : -6)
        .frame(maxWidth: .infinity)
        .background {
            if theme.docked {
                theme.bar.overlay(alignment: .top) { theme.outline.frame(height: 0.5) }.ignoresSafeArea(edges: .bottom)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Buttons

    private var navigation: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(web.backForwardList.backList.suffix(12).reversed(), id: \.self) { item in
                    Button(item.title.flatMap { $0.isEmpty ? nil : $0 } ?? item.url.host ?? "Page") { web.go(to: item) }
                }
            } label: {
                Label("Back", systemImage: theme.kind == .glass ? "chevron.backward" : "arrow.backward")
                    .modifier(BarIcon(surface: false))
            } primaryAction: { web.goBack() }
            .disabled(!web.canGoBack)
            if web.canGoForward {
                Button("Forward", systemImage: theme.kind == .glass ? "chevron.forward" : "arrow.forward") { web.goForward() }
                    .buttonStyle(IconStyle(icon: BarIcon(surface: false)))
            }
        }
        .modifier(FloatingSurface())
    }

    private var menu: some View {
        Menu {
            Section {
                Button("New Tab", systemImage: "plus.square") { open(incognito: false) }
                Button("New Incognito Tab", systemImage: "sunglasses") { open(incognito: true) }
                Button("All Tabs", systemImage: "square.on.square", action: overview)
            }
            if let url = browser.url {
                Section {
                    ShareLink(item: url)
                    if !browser.tab.private { bookmark }
                }
            }
            Section {
                Button("Bookmarks", systemImage: "book") { panel = .bookmarks }
                Button("History", systemImage: "clock.arrow.circlepath") { panel = .history }
            }
            if browser.privateCount > 0 {
                Button("Close Incognito Tabs", systemImage: "xmark") { browser.change(["op": "closePrivate"]) }
            }
            Section {
                Button("Settings", systemImage: "gearshape") { panel = .settings }
            }
        } label: { Label("Menu", systemImage: "ellipsis").modifier(BarIcon()) }
        // Keep the order above when the menu opens upwards.
        .menuOrder(.fixed)
    }

    private var bookmark: some View {
        let saved = browser.session.bookmarks.contains { $0.url == browser.tab.url }
        return Button(saved ? "Remove Bookmark" : "Add Bookmark", systemImage: saved ? "star.fill" : "star") {
            if saved { browser.send(["op": "remove", "url": browser.tab.url]) } else { browser.send(["op": "bookmark"]) }
        }.disabled(browser.tab.url.isEmpty)
    }

    private func open(incognito: Bool) {
        browser.capture()
        browser.newTab(incognito)
    }

    // MARK: Address

    private var address: some View {
        Group {
            if editing {
                AddressField(browser: browser, draft: $draft, editing: $editing)
            } else if small {
                Button { withAnimation(.snappy) { minimized = false } } label: {
                    Text(host).font(theme.label(.footnote)).foregroundStyle(theme.text).lineLimit(1).truncationMode(.head)
                        .padding(.horizontal, 18).frame(maxWidth: 260).fixedSize().frame(height: 32).contentShape(Rectangle())
                }.accessibilityLabel("Show address bar").accessibilityValue(host).accessibilityIdentifier("minimized")
            } else {
                resting
            }
        }
        .frame(maxWidth: small ? nil : .infinity)
        .frame(height: small ? 32 : theme.control)
        .overlay(alignment: .bottomLeading) { LoadingLine(loading: web.isLoading, progress: web.estimatedProgress) }
        .clipShape(RoundedRectangle(cornerRadius: theme.radius))
        .modifier(Surface(radius: theme.radius))
        .offset(x: drag * 0.5)
        .highPriorityGesture(swipe, including: editing ? .subviews : .all)
    }

    private var host: String { browser.url.flatMap { Address($0.absoluteString)?.host } ?? "New Tab" }

    private var resting: some View {
        HStack(spacing: 0) {
            if let url = browser.url {
                PageMenu(browser: browser, web: web, url: url, panel: $panel)
            } else {
                Image(systemName: browser.tab.private ? "sunglasses" : "magnifyingglass").modifier(FieldIcon())
                    .accessibilityHidden(true)
            }
            Button {
                draft = browser.url?.absoluteString ?? ""
                withAnimation(.snappy) { editing = true }
            } label: {
                Group {
                    if browser.url == nil {
                        Text("Search or type URL").foregroundStyle(theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        // Long hosts lose their beginning, so the real domain always stays visible.
                        Text(host).truncationMode(.head).foregroundStyle(theme.text)
                    }
                }
                .font(theme.label(.subheadline)).lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityLabel("Address").accessibilityValue(browser.url?.host ?? "Search or type URL")
            .accessibilityHint("Swipe sideways to change tabs or up to see all tabs")
            .accessibilityAction(named: "All Tabs", overview)
            .accessibilityAction(named: "Next Tab") { browser.step(1) }
            .accessibilityAction(named: "Previous Tab") { browser.step(-1) }
            .accessibilityIdentifier("address")
            .contextMenu {
                if let url = browser.url {
                    Button("Copy Link", systemImage: "document.on.document") { UIPasteboard.general.url = url }
                }
                if UIPasteboard.general.hasStrings || UIPasteboard.general.hasURLs {
                    Button("Paste and Go", systemImage: "document.on.clipboard") {
                        if let text = UIPasteboard.general.string ?? UIPasteboard.general.url?.absoluteString { browser.go(text) }
                    }
                }
            }
            if browser.url != nil || web.isLoading {
                Button(web.isLoading ? "Stop" : "Reload", systemImage: web.isLoading ? "xmark" : "arrow.clockwise") {
                    if web.isLoading { web.stopLoading() } else { web.reload() }
                }.buttonStyle(IconStyle(icon: FieldIcon()))
            }
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($drag) { value, state, _ in
                if abs(value.translation.width) > abs(value.translation.height) { state = value.translation.width }
            }
            .onEnded { value in
                let end = value.predictedEndTranslation
                if abs(end.height) > abs(end.width) {
                    if end.height < -60 { overview() }
                } else if abs(end.width) > 110 {
                    browser.step(end.width < 0 ? 1 : -1)
                }
            }
    }
}

/// Puts a surface behind a group of icons when the bar floats.
private struct FloatingSurface: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        if theme.docked { content } else { content.modifier(Surface(radius: theme.control / 2)) }
    }
}

struct FieldIcon: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.labelStyle(.iconOnly).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.secondary)
            .frame(width: 44, height: theme.control).contentShape(Rectangle())
    }
}

/// Controls for the current page, behind the icon next to its address.
private struct PageMenu: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    let url: URL
    @Binding var panel: Panel?
    @Environment(\.theme) private var theme

    var body: some View {
        let secure = url.scheme == "https" && web.hasOnlySecureContent
        Menu {
            Section(url.host ?? "") {
                Label(secure ? "Connection is secure" : "Connection is not secure",
                      systemImage: secure ? "lock" : "exclamationmark.triangle")
            }
            ControlGroup {
                Button("Zoom Out", systemImage: "minus") { browser.zoom(web.pageZoom - 0.1) }
                Button("\(Int((web.pageZoom * 100).rounded()))%") { browser.zoom(1) }.accessibilityLabel("Reset Zoom")
                Button("Zoom In", systemImage: "plus") { browser.zoom(web.pageZoom + 0.1) }
            }.controlGroupStyle(.compactMenu).menuActionDismissBehavior(.disabled)
            Section {
                Button("Show Reader", systemImage: "doc.plaintext") { Task { await browser.readArticle() } }
                Button("Find in Page", systemImage: "doc.text.magnifyingglass") {
                    web.findInteraction?.presentFindNavigator(showingReplace: false)
                }
                Button(web.desktop ? "Request Mobile Site" : "Request Desktop Site",
                       systemImage: web.desktop ? "iphone" : "desktopcomputer") {
                    web.desktop.toggle()
                    web.reload()
                }
            }
            if !browser.tab.private {
                Section {
                    ForEach(browser.addons.contexts.keys.sorted(), id: \.self) { key in
                        if let context = browser.addons.contexts[key], context.action(for: web) != nil {
                            Button(context.webExtension.displayName ?? key) { context.performAction(for: web) }
                        }
                    }
                    Button("Manage Extensions", systemImage: "puzzlepiece.extension") { panel = .settings }
                }
            }
        } label: {
            if url.scheme == "http" {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(theme.error).modifier(FieldIcon())
            } else {
                TuneMark().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .frame(width: 16, height: 16).modifier(FieldIcon())
            }
        }
        .menuOrder(.fixed)
        .accessibilityLabel(secure ? "Page menu, connection secure" : "Page menu, connection not secure")
    }
}

/// Helium's loading indicator: a thin glowing line along the bottom of the address bar.
/// Nothing draws it as dots and Material as a plain bar.
private struct LoadingLine: View {
    let loading: Bool
    let progress: Double
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bright = false

    var body: some View {
        GeometryReader { area in
            if loading {
                line.frame(width: area.size.width * max(progress, 0.05), height: area.size.height, alignment: .bottom)
                    .clipped()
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

    @ViewBuilder private var line: some View {
        switch theme.kind {
        case .nothing:
            GeometryReader { area in
                Path { path in
                    path.move(to: CGPoint(x: 3, y: area.size.height / 2))
                    path.addLine(to: CGPoint(x: area.size.width, y: area.size.height / 2))
                }.stroke(theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.01, 6]))
            }.frame(height: 6)
        case .material:
            theme.accent.frame(height: 4)
        case .helium, .glass:
            ZStack(alignment: .bottomTrailing) {
                Capsule().fill(theme.accent.opacity(0.64)).frame(height: 1.5)
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: theme.accent.opacity(0.18), location: 0.45),
                                       .init(color: theme.accent.opacity(0.68), location: 0.82),
                                       .init(color: theme.accent, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 4).blur(radius: 4).opacity(bright ? 0.88 : 0.5)
            }
        }
    }
}
