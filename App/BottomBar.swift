import SwiftUI
import WebKit

/// Safari's compact layout: Back, the address and a menu in one row at the bottom.
/// It shrinks while reading. Swipe sideways to change tabs, or up to see all of them.
///
/// The row is always the same views. Their sizes follow `stage`, so nothing is swapped while the bar changes shape.
struct BottomBar: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    let stage: Stage
    @Binding var draft: String
    @Binding var editing: Bool
    @Binding var menu: BarMenu?
    let content: MenuContent
    @Environment(\.theme) private var theme
    @State private var room: CGFloat = 0
    @State private var label: CGFloat = 0
    @State private var axis: Axis?
    @GestureState private var touching = false

    /// Height of the pill.
    private static let pill: CGFloat = 34

    private var shrink: CGFloat { editing ? 0 : stage.collapse }
    private var small: Bool { shrink > 0.5 }
    private var height: CGFloat { mix(theme.control, Self.pill, shrink) }

    var body: some View {
        let gap: CGFloat = theme.docked ? 2 : 8
        let button = max(theme.control, 44)
        let left = button * (web.canGoForward ? 2 : 1)
        let hidden = editing ? 1 : shrink
        let full = room - (left + gap) * (1 - hidden) - (button + gap) * (1 - shrink)
        let pill = min(label * 0.88 + 40, 280)
        SurfaceGroup {
            HStack(spacing: 0) {
                navigation.modifier(Pod(amount: hidden, width: left, gap: gap, edge: .trailing))
                address.frame(width: room > 0 ? max(mix(full, pill, shrink), 0) : nil)
                ZStack {
                    if editing {
                        Button("Cancel", systemImage: "xmark") { editing = false }
                            .buttonStyle(IconStyle(icon: BarIcon(surface: false)))
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        menuButton.transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }.modifier(Pod(amount: shrink, width: button, gap: gap, edge: .leading, strong: !editing))
            }
            .buttonStyle(PressStyle())
            .frame(height: height)
        }
        // Menu icons are the color of their text.
        .tint(theme.text)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .background {
            Text(host).font(theme.label(.subheadline)).lineLimit(1).fixedSize().hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { label = $0 }
                .accessibilityHidden(true)
        }
        .animation(theme.move, value: editing)
        .animation(theme.move, value: web.canGoForward)
        .frame(maxWidth: 640)
        .padding(.horizontal, theme.docked ? 8 : 16)
        .padding(.top, 6)
        .padding(.bottom, editing ? 6 : theme.docked ? 6 - 8 * shrink : -6 - 6 * shrink)
        .frame(maxWidth: .infinity)
        .background {
            if theme.docked {
                theme.bar.overlay(alignment: .top) { theme.outline.frame(height: 0.5) }.ignoresSafeArea(edges: .bottom)
            }
        }
        .offset(y: stage.away * 70 - stage.pull * 90).opacity((1 - min(stage.pull * 2.5, 1)) * (1 - stage.away))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func mix(_ from: CGFloat, _ to: CGFloat, _ part: CGFloat) -> CGFloat { from + (to - from) * part }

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
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder private var menuButton: some View {
        if theme.kind == .glass {
            Menu { SystemMenuItems(groups: content.groups(.main)) } label: {
                Label("Menu", systemImage: "ellipsis").modifier(BarIcon(surface: false))
            }
            // Keep the order when the menu opens upwards.
            .menuOrder(.fixed)
        } else {
            Button("Menu", systemImage: "ellipsis") { menu = .main }.buttonStyle(IconStyle(icon: BarIcon(surface: false, strong: true)))
        }
    }

    // MARK: Address

    private var address: some View {
        ZStack {
            if editing {
                AddressField(browser: browser, draft: $draft, editing: $editing).transition(.opacity)
            } else {
                resting.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .overlay(alignment: .bottomLeading) {
            LoadingLine(loading: web.isLoading, progress: web.estimatedProgress)
                .padding(.horizontal, theme.kind == .nothing || theme.kind == .material ? theme.radius * 0.8 : 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.radius))
        .modifier(Surface(radius: theme.radius))
        .highPriorityGesture(swipe, including: editing ? .subviews : .all)
        .onChange(of: touching) { if !touching { release() } }
    }

    private var host: String { browser.url.flatMap { Address($0.absoluteString)?.host } ?? "New Tab" }

    private var resting: some View {
        HStack(spacing: 0) {
            Group {
                if let url = browser.url {
                    PageMenu(browser: browser, web: web, url: url, menu: $menu, content: content)
                } else {
                    Image(systemName: browser.tab.private ? "sunglasses" : "magnifyingglass").modifier(FieldIcon())
                        .accessibilityHidden(true)
                }
            }.modifier(Tucked(amount: shrink, width: 44, gap: 0, edge: .leading))
            Button {
                if small { withAnimation(theme.move) { stage.collapse = 0 } } else { edit() }
            } label: {
                title.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityLabel(small ? "Show address bar" : "Address")
            .accessibilityValue(browser.url?.host ?? "Search or type URL")
            .accessibilityHint("Swipe sideways to change tabs or up to see all tabs")
            .accessibilityAction(named: "All Tabs", content.overview)
            .accessibilityAction(named: "Next Tab") { browser.step(1) }
            .accessibilityAction(named: "Previous Tab") { browser.step(-1) }
            .accessibilityIdentifier(small ? "minimized" : "address")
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
                }
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(IconStyle(icon: FieldIcon()))
                .modifier(Tucked(amount: shrink, width: 44, gap: 0, edge: .trailing))
            }
        }
    }

    /// The host, which the next tab's host replaces while the tabs slide.
    private var title: some View {
        let width = max(stage.size.width, 1)
        let part = min(abs(stage.slide) / width, 1)
        let side: CGFloat = stage.slide < 0 ? 1 : -1
        return ZStack {
            line(browser.url == nil ? nil : host).opacity(1 - part * 1.6).offset(x: stage.slide * 0.5)
            if stage.slide != 0, let next = browser.neighbor(Int(side)) {
                line(name(next)).opacity(part * 1.6 - 0.6).offset(x: side * width * 0.5 * (1 - part))
                    .accessibilityHidden(true)
            }
        }.scaleEffect(1 - 0.12 * shrink)
    }

    private func name(_ next: Browser.Neighbor) -> String? {
        if case .tab(let tab) = next, !tab.url.isEmpty { return Address(tab.url)?.host ?? tab.url }
        return nil
    }

    @ViewBuilder private func line(_ host: String?) -> some View {
        Group {
            if let host {
                // Long hosts lose their beginning, so the real domain always stays visible.
                Text(host).truncationMode(.head).foregroundStyle(theme.text)
            } else {
                Text("Search or type URL").foregroundStyle(theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.font(theme.label(.subheadline)).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func edit() {
        draft = browser.url?.absoluteString ?? ""
        withAnimation(theme.move) { editing = true }
    }

    // MARK: Moving between tabs

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                let move = value.translation
                if axis == nil {
                    axis = abs(move.width) > abs(move.height) ? .horizontal : .vertical
                    // The page's picture is needed as soon as the finger lets go.
                    browser.capture()
                }
                guard Motion.on else { return }
                if axis == .horizontal {
                    // Without a tab on that side, the page pulls back.
                    stage.slide = browser.neighbor(move.width < 0 ? 1 : -1) == nil ? move.width * 0.22 : move.width
                } else {
                    stage.pull = min(max(-move.height / 340, 0), 1)
                }
            }
            .onEnded { value in
                let end = value.predictedEndTranslation
                if axis == .vertical, end.height < -60 {
                    axis = nil
                    content.overview()
                } else if axis == .horizontal, abs(end.width) > 110, end.width * value.translation.width > 0,
                          browser.neighbor(end.width < 0 ? 1 : -1) != nil {
                    axis = nil
                    stage.turn(end.width < 0 ? 1 : -1, in: browser)
                } else {
                    release()
                }
            }
    }

    /// Lets the page spring back, also when the system takes the touch away.
    private func release() {
        guard axis != nil else { return }
        axis = nil
        withAnimation(theme.move) {
            stage.slide = 0
            stage.pull = 0
        }
    }
}

/// A round button next to the address, on its own surface when the bar floats. It shrinks and slips behind the address.
///
/// Liquid Glass draws what is on it in a layer of its own that ignores fading and scaling from outside. So the icon
/// fades on the glass, and the glass itself gets smaller until the address covers it.
private struct Pod: ViewModifier {
    let amount: CGFloat
    let width: CGFloat
    let gap: CGFloat
    /// The side that faces the address.
    let edge: HorizontalEdge
    var strong = false
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let left = edge == .trailing
        let size = 1 - 0.55 * min(max(amount, 0), 1)
        let fade = 1 - min(max(amount, 0) * 1.6, 1)
        Group {
            if theme.docked {
                content.scaleEffect(size).frame(width: width * size, height: theme.control * size)
            } else {
                content.scaleEffect(size).opacity(fade).frame(width: width * size, height: theme.control * size)
                    .modifier(Surface(radius: theme.control / 2, strong: strong && theme.kind == .material))
            }
        }
        .opacity(theme.kind == .glass ? 1 : fade)
        .offset(x: (left ? 1 : -1) * amount * (width * size + 6))
        .frame(width: max(width * (1 - amount), 0), alignment: left ? .trailing : .leading)
        .padding(left ? .trailing : .leading, max(gap * (1 - amount), 0))
        .allowsHitTesting(amount < 0.3).accessibilityHidden(amount > 0.5)
    }
}

/// Folds an icon inside the address: it gets narrower, smaller and fainter, and gives its space away.
private struct Tucked: ViewModifier {
    let amount: CGFloat
    let width: CGFloat
    let gap: CGFloat
    /// The side that faces the address.
    let edge: HorizontalEdge

    func body(content: Content) -> some View {
        let toward: Alignment = edge == .trailing ? .trailing : .leading
        content.fixedSize()
            .scaleEffect(1 - 0.5 * amount, anchor: edge == .trailing ? .trailing : .leading)
            .opacity(1 - min(amount * 1.5, 1))
            .frame(width: max(width * (1 - amount), 0), alignment: toward)
            .padding(edge == .trailing ? .trailing : .leading, max(gap * (1 - amount), 0))
            .allowsHitTesting(amount < 0.3).accessibilityHidden(amount > 0.5)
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
    @Binding var menu: BarMenu?
    let content: MenuContent
    @Environment(\.theme) private var theme

    var body: some View {
        let secure = url.scheme == "https" && web.hasOnlySecureContent
        Group {
            if theme.kind == .glass {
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
                    SystemMenuItems(groups: content.groups(.page))
                } label: { icon }
                .menuOrder(.fixed)
            } else {
                Button { menu = .page } label: { icon }
            }
        }
        .accessibilityLabel(secure ? "Page menu, connection secure" : "Page menu, connection not secure")
        .accessibilityIdentifier("page-menu")
    }

    @ViewBuilder private var icon: some View {
        if url.scheme == "http" {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(theme.error).modifier(FieldIcon())
        } else {
            TuneMark().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 16, height: 16).modifier(FieldIcon())
        }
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
            WavyLine()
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
