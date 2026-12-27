import SwiftUI

/// All open tabs as a grid of page pictures, with Safari's controls below.
struct TabOverview: View {
    @ObservedObject var browser: Browser
    @Binding var shown: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var incognito: Bool
    @State private var query = ""
    @Environment(\.theme) private var theme

    init(browser: Browser, shown: Binding<Bool>) {
        self.browser = browser
        _shown = shown
        _incognito = State(initialValue: browser.tab.private)
    }

    private var tabs: [Tab] {
        browser.session.tabs.filter {
            $0.private == incognito && (query.isEmpty || $0.label.localizedCaseInsensitiveContains(query)
                || $0.url.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                search
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(tabs) { tab in
                        TabCard(tab: tab, icon: browser.icon(tab.url), preview: browser.previews[tab.id],
                                selected: tab.id == browser.tab.id,
                                select: { select(tab) }, close: { close(tab) })
                            .id(tab.id)
                            .contextMenu { actions(tab) }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }.padding(.horizontal, 16).padding(.bottom, 24)
            }
            .onAppear { scroll.scrollTo(browser.tab.id, anchor: .center) }
        }
        .overlay {
            if tabs.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No Incognito Tabs", systemImage: "sunglasses",
                                           description: Text("Pages opened here are not saved to history."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
        .background(theme.page.ignoresSafeArea())
        .environment(\.colorScheme, incognito ? .dark : scheme)
        .sensoryFeedback(.selection, trigger: incognito)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { hide() }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.secondary)
            TextField("Search tabs", text: $query).font(theme.font(.body)).foregroundStyle(theme.text)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                    .foregroundStyle(theme.secondary)
            }
        }
        .padding(.horizontal, 14).frame(height: 40)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: min(theme.radius, 20)))
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var controls: some View {
        SurfaceGroup {
            HStack(spacing: 8) {
                Button("New Tab", systemImage: "plus") {
                    browser.newTab(incognito)
                    hide()
                }.buttonStyle(IconStyle(icon: BarIcon()))
                Spacer(minLength: 0)
                Picker("Tabs", selection: $incognito.animation(.snappy)) {
                    Text("Incognito").tag(true)
                    let count = browser.session.tabs.count - browser.privateCount
                    Text("\(count) Tab\(count == 1 ? "" : "s")").tag(false)
                }.pickerStyle(.segmented).frame(maxWidth: 220)
                Spacer(minLength: 0)
                Button("Done", systemImage: "checkmark", action: hide).buttonStyle(IconStyle(icon: BarIcon()))
            }
        }
        .padding(.horizontal, theme.docked ? 8 : 16).padding(.top, 6).padding(.bottom, theme.docked ? 6 : -6)
        .background {
            if theme.docked {
                theme.bar.overlay(alignment: .top) { theme.outline.frame(height: 0.5) }.ignoresSafeArea(edges: .bottom)
            }
        }
    }

    @ViewBuilder private func actions(_ tab: Tab) -> some View {
        if let url = URL(string: tab.url), !tab.url.isEmpty {
            ShareLink(item: url)
            Button("Copy Link", systemImage: "document.on.document") { UIPasteboard.general.url = url }
        }
        Button("Close Tab", systemImage: "xmark", role: .destructive) { close(tab) }
        let others = browser.session.tabs.filter { $0.private == tab.private && $0.id != tab.id }
        if !others.isEmpty {
            Button("Close Other Tabs", systemImage: "xmark.square", role: .destructive) { others.forEach(close) }
        }
    }

    private func select(_ tab: Tab) {
        browser.change(["op": "select", "id": tab.id])
        hide()
    }

    private func close(_ tab: Tab) {
        withAnimation(.snappy) { browser.change(["op": "close", "id": tab.id]) }
    }

    /// Leaving the overview shows the kind of tabs that was being looked at, when there are any.
    private func hide() {
        if browser.tab.private != incognito, let last = browser.session.tabs.last(where: { $0.private == incognito }) {
            browser.change(["op": "select", "id": last.id])
        }
        withAnimation(.snappy) { shown = false }
    }
}

private struct CloseIcon: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.labelStyle(.iconOnly).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.text)
            .frame(width: 26, height: 26).background(theme.field, in: Circle())
            .overlay { Circle().strokeBorder(theme.outline, lineWidth: 0.5) }
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

private struct TabCard: View {
    let tab: Tab
    let icon: UIImage?
    let preview: UIImage?
    let selected: Bool
    let select: () -> Void
    let close: () -> Void
    @Environment(\.theme) private var theme
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius)
        VStack(spacing: 8) {
            Button(action: select) {
                Color.clear.aspectRatio(0.74, contentMode: .fit)
                    .overlay(alignment: .top) {
                        if let preview {
                            Image(uiImage: preview).resizable().scaledToFill()
                        } else {
                            SiteIcon(image: icon, url: tab.url, size: 44).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .background(theme.tile).clipShape(shape)
                    .overlay { shape.strokeBorder(selected ? theme.accent : theme.outline, lineWidth: selected ? 3 : 1) }
                    .contentShape(shape)
            }
            .accessibilityLabel(tab.label).accessibilityIdentifier("tab")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction(named: "Close Tab", close)
            .overlay(alignment: .topTrailing) {
                Button("Close Tab", systemImage: "xmark", action: close)
                    .buttonStyle(IconStyle(icon: CloseIcon()))
            }
            HStack(spacing: 6) {
                SiteIcon(image: icon, url: tab.url)
                Text(tab.label).font(theme.font(.footnote, .medium)).foregroundStyle(theme.text).lineLimit(1)
            }.accessibilityHidden(true)
        }
        .buttonStyle(PressStyle())
        .offset(x: drag).opacity(1 + drag / 300)
        // Swipe a tab away to the left to close it.
        .simultaneousGesture(DragGesture(minimumDistance: 24)
            .updating($drag) { value, state, _ in
                if -value.translation.width > abs(value.translation.height) { state = value.translation.width }
            }
            .onEnded { value in
                if value.translation.width < -90, -value.translation.width > abs(value.translation.height) { close() }
            })
    }
}
