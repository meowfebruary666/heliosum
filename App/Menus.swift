import SwiftUI

/// The bar's two menus. Liquid Glass shows them as system menus, the other themes draw their own.
enum BarMenu { case main, page }

struct MenuEntry: Identifiable {
    let title: String
    let icon: String
    var destructive = false
    let run: () -> Void
    var id: String { title }
}

struct MenuGroup: Identifiable {
    let id: Int
    let entries: [MenuEntry]
}

/// What the menus offer, in Helium's order.
@MainActor
struct MenuContent {
    let browser: Browser
    let show: (Panel) -> Void
    let overview: () -> Void

    func groups(_ menu: BarMenu) -> [MenuGroup] {
        let groups = menu == .main ? main : page
        return groups.filter { !$0.isEmpty }.enumerated().map { MenuGroup(id: $0.offset, entries: $0.element) }
    }

    private var main: [[MenuEntry]] {
        var current: [MenuEntry] = []
        if let url = browser.url {
            current.append(MenuEntry(title: "Share", icon: "square.and.arrow.up") { Self.share(url) })
            if !browser.tab.private && !browser.tab.url.isEmpty {
                let address = browser.tab.url
                let saved = browser.session.bookmarks.contains { $0.url == address }
                current.append(MenuEntry(title: saved ? "Remove Bookmark" : "Add Bookmark", icon: saved ? "star.fill" : "star") {
                    if saved {
                        browser.send(["op": "remove", "url": address])
                    } else {
                        browser.send(["op": "bookmark"])
                        Sparks.shared.fireAtMenu()
                    }
                })
            }
        }
        var incognito: [MenuEntry] = []
        if browser.privateCount > 0 {
            incognito.append(MenuEntry(title: "Close Incognito Tabs", icon: "xmark") {
                Reveal.run(from: nil, theme: .current) { browser.change(["op": "closePrivate"]) }
            })
        }
        return [
            [MenuEntry(title: "New Tab", icon: "plus.square") { open(incognito: false) },
             MenuEntry(title: "New Incognito Tab", icon: "sunglasses") { open(incognito: true) },
             MenuEntry(title: "All Tabs", icon: "square.on.square", run: overview)],
            current,
            [MenuEntry(title: "Bookmarks", icon: "book") { show(.bookmarks) },
             MenuEntry(title: "History", icon: "clock.arrow.circlepath") { show(.history) }],
            incognito,
            [MenuEntry(title: "Settings", icon: "gearshape") { show(.settings) }]
        ]
    }

    private var page: [[MenuEntry]] {
        guard let web = browser.web else { return [] }
        var extensions: [MenuEntry] = []
        if !browser.tab.private {
            for (key, context) in browser.addons.contexts.sorted(by: { $0.key < $1.key }) where context.action(for: web) != nil {
                extensions.append(MenuEntry(title: context.webExtension.displayName ?? key, icon: "puzzlepiece.extension.fill") {
                    context.performAction(for: web)
                })
            }
            extensions.append(MenuEntry(title: "Manage Extensions", icon: "puzzlepiece.extension") { show(.settings) })
        }
        return [
            [MenuEntry(title: "Show Reader", icon: "doc.plaintext") { Task { await browser.readArticle() } },
             MenuEntry(title: "Find in Page", icon: "doc.text.magnifyingglass") {
                 web.findInteraction?.presentFindNavigator(showingReplace: false)
             },
             MenuEntry(title: web.desktop ? "Request Mobile Site" : "Request Desktop Site",
                       icon: web.desktop ? "iphone" : "desktopcomputer") {
                 web.desktop.toggle()
                 web.reload()
             }],
            extensions
        ]
    }

    private func open(incognito: Bool) {
        browser.capture()
        if incognito == browser.tab.private {
            browser.newTab(incognito)
        } else {
            Reveal.run(from: nil, theme: .current) { browser.newTab(incognito) }
        }
    }

    private static func share(_ url: URL) {
        guard let front = Dialog.front else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = front.view
        front.present(sheet, animated: true)
    }
}

/// Menu entries for a system menu.
struct SystemMenuItems: View {
    let groups: [MenuGroup]

    var body: some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.entries) { entry in
                    Button(entry.title, systemImage: entry.icon, role: entry.destructive ? .destructive : nil, action: entry.run)
                }
            }
        }
    }
}

/// A menu drawn by the theme, above the bar.
struct MenuLayer: View {
    @ObservedObject var browser: Browser
    let menu: BarMenu
    let content: MenuContent
    let close: () -> Void
    @Environment(\.theme) private var theme
    @State private var open = !Motion.on

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.kind == .helium ? 10 : theme.kind == .nothing ? 24 : 4)
        ZStack(alignment: menu == .main ? .bottomTrailing : .bottomLeading) {
            Color.black.opacity(0.12).ignoresSafeArea().onTapGesture(perform: close)
                .accessibilityElement().accessibilityLabel("Close Menu").accessibilityAddTraits(.isButton)
                .accessibilityAction { close() }
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
            .frame(width: 268).background(theme.panel, in: shape).clipShape(shape)
            .overlay { if theme.kind != .material { shape.strokeBorder(theme.outline, lineWidth: 1) } }
            .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, theme.inset + 10)
            .scaleEffect(open ? 1 : 0.3, anchor: menu == .main ? .bottomTrailing : .bottomLeading)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear { withAnimation(.spring(duration: 0.38, bounce: 0.32)) { open = true } }
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if menu == .page, let web = browser.web, let url = browser.url {
                PageSummary(browser: browser, web: web, url: url)
                Rule().padding(.horizontal, 16).padding(.vertical, 6)
            }
            ForEach(content.groups(menu)) { group in
                if group.id > 0 { Rule().padding(.horizontal, theme.kind == .nothing ? 16 : 0).padding(.vertical, 6) }
                ForEach(group.entries) { entry in
                    Button {
                        close()
                        entry.run()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: entry.icon).font(.system(size: 16, weight: .medium)).frame(width: 24)
                                .foregroundStyle(entry.destructive ? theme.error : theme.secondary)
                            Text(entry.title).font(theme.font(.callout)).lineLimit(1)
                                .foregroundStyle(entry.destructive ? theme.error : theme.text)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 16).frame(minHeight: theme.kind == .helium ? 44 : 48).contentShape(Rectangle())
                    }.buttonStyle(MenuRowStyle())
                }
            }
        }.padding(.vertical, 8)
    }
}

private struct MenuRowStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? theme.highlight : .clear)
    }
}

/// The site, whether its connection is secure, and the zoom level.
private struct PageSummary: View {
    @ObservedObject var browser: Browser
    let web: BrowserTab
    let url: URL
    @Environment(\.theme) private var theme

    var body: some View {
        let secure = url.scheme == "https" && web.hasOnlySecureContent
        VStack(alignment: .leading, spacing: 10) {
            Text(url.host ?? "").font(theme.font(.callout, .semibold)).foregroundStyle(theme.text).lineLimit(1).truncationMode(.head)
            Label(secure ? "Connection is secure" : "Connection is not secure",
                  systemImage: secure ? "lock" : "exclamationmark.triangle")
                .font(theme.label(.caption)).foregroundStyle(secure ? theme.secondary : theme.error)
            HStack(spacing: 0) {
                step("Zoom Out", "minus", -0.1)
                Button("\(Int((web.pageZoom * 100).rounded()))%") { browser.zoom(1) }
                    .font(theme.label(.subheadline)).foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity, minHeight: 44).accessibilityLabel("Reset Zoom")
                step("Zoom In", "plus", 0.1)
            }
            .buttonStyle(PressStyle())
            .background(theme.kind == .nothing ? theme.sheet : theme.field, in: RoundedRectangle(cornerRadius: min(theme.radius, 22)))
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
    }

    private func step(_ title: String, _ icon: String, _ change: CGFloat) -> some View {
        Button(title, systemImage: icon) { browser.zoom(web.pageZoom + change) }
            .labelStyle(IconArea()).foregroundStyle(theme.text)
    }
}

private struct IconArea: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon.font(.system(size: 15, weight: .semibold)).frame(width: 56, height: 44).contentShape(Rectangle())
    }
}
