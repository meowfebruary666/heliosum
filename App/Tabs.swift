import SwiftUI

/// A page on its way between the whole screen and its card.
private struct Flight {
    let image: UIImage
    var card: CGRect
    var open: Bool
    /// How far a finger had pulled the page up already.
    var pull: CGFloat = 0
}

/// All open tabs as a grid of page pictures, with Safari's controls below.
struct TabOverview: View {
    @ObservedObject var browser: Browser
    @Binding var shown: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var incognito: Bool
    @State private var query = ""
    @State private var frames: [UInt64: CGRect] = [:]
    @State private var flight: Flight?
    @State private var here = !Motion.on
    @Environment(\.theme) private var theme

    init(browser: Browser, shown: Binding<Bool>, pull: CGFloat = 0) {
        self.browser = browser
        _shown = shown
        _incognito = State(initialValue: browser.tab.private)
        if Motion.on, let image = browser.previews[browser.tab.id] {
            _flight = State(initialValue: Flight(image: image, card: .zero, open: true, pull: pull))
        }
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
                SearchBox(prompt: "Search tabs", text: $query)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(tabs) { tab in
                        TabCard(tab: tab, icon: browser.icon(tab.url), preview: browser.previews[tab.id],
                                selected: tab.id == browser.tab.id,
                                select: { select(tab) }, close: { close(tab) })
                            .id(tab.id)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[tab.id] = $0 }
                            .contextMenu { actions(tab) }
                            .transition(.departure(theme.kind))
                    }
                }.padding(.horizontal, 16).padding(.bottom, 24)
            }
            .onAppear {
                scroll.scrollTo(browser.tab.id, anchor: .center)
                withAnimation(theme.move) { here = true }
                land()
            }
        }
        .overlay {
            if tabs.isEmpty {
                if query.isEmpty {
                    EmptyNote(title: "No Incognito Tabs", icon: "sunglasses",
                              detail: "Pages opened here are not saved to history.")
                } else {
                    EmptyNote(title: "No results", icon: "magnifyingglass")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { controls.offset(y: here ? 0 : 70).opacity(here ? 1 : 0) }
        .background(theme.page.ignoresSafeArea())
        .overlay { if let flight { picture(flight) } }
        .environment(\.colorScheme, incognito ? .dark : scheme)
        .sensoryFeedback(.selection, trigger: incognito)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { hide() }
    }

    private var controls: some View {
        SurfaceGroup {
            HStack(spacing: 8) {
                Button("New Tab", systemImage: "plus") {
                    browser.newTab(incognito)
                    hide()
                }.buttonStyle(IconStyle(icon: BarIcon()))
                Spacer(minLength: 0)
                let count = browser.session.tabs.count - browser.privateCount
                Segments(options: [("Incognito", true), ("\(count) Tab\(count == 1 ? "" : "s")", false)],
                         selection: $incognito.animation(theme.move)).frame(maxWidth: 230)
                Spacer(minLength: 0)
                Button("Done", systemImage: "checkmark", action: { hide() }).buttonStyle(IconStyle(icon: BarIcon()))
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
        guard Motion.on, flight == nil, let image = browser.previews[tab.id], let card = frames[tab.id] else {
            hide()
            return
        }
        flight = Flight(image: image, card: page(card), open: false)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86), completionCriteria: .logicallyComplete) {
            flight?.open = true
            here = false
        } completion: { leave(nil) }
    }

    private func close(_ tab: Tab) {
        if let frame = frames[tab.id] { Sparks.shared.fire(in: page(frame)) }
        withAnimation(Motion.on ? .spring(duration: 0.55, bounce: 0.2) : .snappy) {
            browser.change(["op": "close", "id": tab.id])
        }
        frames[tab.id] = nil
    }

    /// The picture's part of a card, without the title below it.
    private func page(_ card: CGRect) -> CGRect {
        CGRect(x: card.minX, y: card.minY, width: card.width, height: card.width / 0.74)
    }

    /// Shrinks the page that was open into its card.
    private func land() {
        guard flight != nil else { return }
        let id = browser.tab.id
        Task {
            // Scrolling to the card takes a moment.
            try? await Task.sleep(for: .milliseconds(60))
            guard let card = frames[id] else {
                flight = nil
                return
            }
            flight?.card = page(card)
            withAnimation(.spring(response: 0.46, dampingFraction: 0.8)) { flight?.open = false } completion: { flight = nil }
        }
    }

    private func picture(_ flight: Flight) -> some View {
        GeometryReader { area in
            let frame = flight.open ? Stage.frame(in: area.size, pull: flight.pull) : flight.card
            Image(uiImage: flight.image).resizable().scaledToFill()
                .frame(width: frame.width, height: frame.height, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: !flight.open ? theme.cardRadius : flight.pull > 0 ? Stage.radius(pull: flight.pull, slide: 0) : 44))
                .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
                .position(x: frame.midX, y: frame.midY)
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Leaving the overview shows the kind of tabs that was being looked at, when there are any.
    private func hide() { leave(theme.move) }

    private func leave(_ animation: Animation?) {
        if browser.tab.private != incognito, let last = browser.session.tabs.last(where: { $0.private == incognito }) {
            browser.change(["op": "select", "id": last.id])
        }
        withAnimation(animation) { shown = false }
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
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.75))) private var drag: CGFloat = 0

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
