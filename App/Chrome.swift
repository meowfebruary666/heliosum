import SwiftUI
import WebKit

/// Helium's horizontal tabs: detached rounded tabs that shrink, then scroll, with the new tab button after them.
struct TabStrip: View {
    @ObservedObject var browser: Browser
    let search: () -> Void

    private var tabs: [Tab] { browser.session.tabs.filter { $0.private == browser.tab.private } }

    var body: some View {
        GeometryReader { area in
            let tabs = tabs
            let room = max(area.size.width - 2 * Metrics.bar - 4, 0)
            let width = min(Metrics.tabWidth, max(Metrics.minimumTabWidth, room / CGFloat(max(tabs.count, 1))))
            HStack(spacing: 2) {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                                TabItem(browser: browser, tab: tab,
                                        divider: index + 1 < tabs.count && tab.id != browser.tab.id
                                            && tabs[index + 1].id != browser.tab.id)
                                    .frame(width: width).id(tab.id)
                            }
                        }
                    }
                    .frame(width: min(width * CGFloat(tabs.count), room))
                    .onAppear { scroll.scrollTo(browser.tab.id) }
                    .onChange(of: browser.tab.id) { _, id in withAnimation(.easeOut(duration: 0.2)) { scroll.scrollTo(id) } }
                }
                Button("New Tab", systemImage: "plus") { browser.newTab(browser.tab.private) }
                Spacer(minLength: 0)
                Button("Search Tabs", systemImage: "chevron.down", action: search)
                    .accessibilityValue("\(browser.session.tabs.count)")
            }.buttonStyle(BarButtonStyle())
        }.frame(height: Metrics.bar)
    }
}

private struct TabItem: View {
    @ObservedObject var browser: Browser
    let tab: Tab
    let divider: Bool

    private var active: Bool { browser.tab.id == tab.id }

    var body: some View {
        HStack(spacing: 0) {
            Button { browser.change(["op": "select", "id": tab.id]) } label: {
                HStack(spacing: 7) {
                    if active && browser.web?.isLoading == true {
                        ProgressView().controlSize(.mini).tint(Palette.accent).frame(width: 16, height: 16)
                    } else {
                        SiteIcon(image: browser.icon(tab.url), url: tab.url)
                    }
                    Text(tab.label).font(.footnote).foregroundStyle(active ? Palette.text : Palette.secondary)
                        .fadingTail()
                }.padding(.leading, 10).padding(.trailing, active ? 0 : 6).frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityAction(named: "Close Tab", close)
            if active {
                Button("Close Tab", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly).font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 30, height: Metrics.bar).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .background(active ? Palette.field : .clear, in: RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(alignment: .trailing) {
            if divider { Palette.divider.frame(width: 1, height: 16) }
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Metrics.radius))
        .contextMenu {
            if let url = URL(string: tab.url), !tab.url.isEmpty {
                Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = url }
            }
            Button("Close", systemImage: "xmark", action: close)
            Button("Close Other Tabs", systemImage: "xmark.square") {
                for other in browser.session.tabs where other.private == tab.private && other.id != tab.id {
                    browser.change(["op": "close", "id": other.id])
                }
            }.disabled(browser.session.tabs.filter { $0.private == tab.private }.count < 2)
        }
    }

    private func close() { browser.change(["op": "close", "id": tab.id]) }
}

struct Toolbar: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    @Binding var editing: Bool
    @Binding var panel: Panel?

    var body: some View {
        HStack(spacing: 2) {
            if !editing {
                Button("Back", systemImage: "arrow.left") { web.goBack() }.disabled(!web.canGoBack)
                // Narrow windows drop Forward first, so it only appears when it does something.
                if web.canGoForward { Button("Forward", systemImage: "arrow.right") { web.goForward() } }
                Button(web.isLoading ? "Stop" : "Reload", systemImage: web.isLoading ? "xmark" : "arrow.clockwise") {
                    if web.isLoading { web.stopLoading() } else { web.reload() }
                }.disabled(browser.url == nil && !web.isLoading)
            }
            AddressBar(browser: browser, web: web, editing: $editing)
                .id(browser.tab.id).padding(.horizontal, 2)
            if !editing {
                if browser.tab.private { incognito } else { extensions }
                AppMenu(browser: browser, web: web, panel: $panel)
            }
        }
        .buttonStyle(BarButtonStyle())
        // Menu icons are the color of their text.
        .tint(Palette.text)
    }

    private var incognito: some View {
        Menu {
            Section("Incognito") {
                Button("Close Incognito Tabs", systemImage: "xmark") { browser.change(["op": "closePrivate"]) }
            }
        } label: { Label("Incognito", systemImage: "sunglasses.fill").barIcon() }
    }

    private var extensions: some View {
        Menu {
            ForEach(browser.addons.contexts.keys.sorted(), id: \.self) { key in
                if let context = browser.addons.contexts[key], context.action(for: web) != nil {
                    Button(context.webExtension.displayName ?? key) { context.performAction(for: web) }
                }
            }
            Divider()
            Button("Manage Extensions", systemImage: "gearshape") { panel = .settings }
        } label: { Label("Extensions", systemImage: "puzzlepiece.extension").barIcon() }
    }
}

/// Helium's app menu, in its order and without the entries that have no equivalent on iPhone.
private struct AppMenu: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    @Binding var panel: Panel?

    var body: some View {
        Menu {
            Section {
                Button("New Tab", systemImage: "plus.square") { browser.newTab(false) }
                Button("New Incognito Tab", systemImage: "sunglasses") { browser.newTab(true) }
            }
            Section {
                Button("History", systemImage: "clock.arrow.circlepath") { panel = .history }
                Button("Bookmarks", systemImage: "star") { panel = .bookmarks }
                Button("Extensions", systemImage: "puzzlepiece.extension") { panel = .settings }
            }
            ControlGroup {
                Button("Zoom Out", systemImage: "minus") { browser.zoom(web.pageZoom - 0.1) }
                Button("\(Int((web.pageZoom * 100).rounded()))%") { browser.zoom(1) }
                    .accessibilityLabel("Reset Zoom")
                Button("Zoom In", systemImage: "plus") { browser.zoom(web.pageZoom + 0.1) }
            }.controlGroupStyle(.compactMenu).menuActionDismissBehavior(.disabled)
            Section {
                Button("Find in Page", systemImage: "doc.text.magnifyingglass") {
                    web.findInteraction?.presentFindNavigator(showingReplace: false)
                }
                if let url = browser.url {
                    Menu("Save and Share", systemImage: "square.and.arrow.up") {
                        ShareLink(item: url)
                        Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = url }
                    }
                }
                Menu("More Tools", systemImage: "wrench.and.screwdriver") {
                    Button("Reader", systemImage: "doc.plaintext") { Task { await browser.readArticle() } }
                    Button(web.desktop ? "Request Mobile Site" : "Request Desktop Site", systemImage: "desktopcomputer") {
                        web.desktop.toggle()
                        web.reload()
                    }
                }.disabled(web.url == nil)
            }
            Section {
                Button("Settings", systemImage: "gearshape") { panel = .settings }
            }
        } label: {
            Label { Text("Menu") } icon: { Image(systemName: "ellipsis").rotationEffect(.degrees(90)) }.barIcon()
        }
        // Keep the order above when the menu opens upwards.
        .menuOrder(.fixed)
    }
}
