import SwiftUI

/// Helium's new tab page is only a centered grid of shortcuts. The other themes add their own header.
struct NewTabPage: View {
    @ObservedObject var browser: Browser
    let open: (String) -> Void
    @Environment(\.theme) private var theme
    private let columns = 4

    /// Bookmarks, then recently visited sites, without repeating a site from history.
    static func shortcuts(_ session: Session, limit: Int = 8) -> [Page] {
        var pages = Array(session.bookmarks.prefix(limit))
        var hosts = Set(pages.compactMap { Address($0.url)?.host })
        for page in session.history where pages.count < limit {
            if let host = Address(page.url)?.host, hosts.insert(host).inserted { pages.append(page) }
        }
        return pages
    }

    var body: some View {
        let pages = Self.shortcuts(browser.session)
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    ForEach(Array(stride(from: 0, to: pages.count, by: columns)), id: \.self) { start in
                        HStack(spacing: 0) {
                            ForEach(pages[start..<min(start + columns, pages.count)]) { tile($0) }
                            // Safari fills rows from the leading edge.
                            if theme.kind == .glass { Spacer(minLength: 0) }
                        }
                    }
                }
                .frame(maxWidth: 88 * CGFloat(columns))
                .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: theme.kind == .glass ? .top : .center)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background { if theme.kind == .nothing { DotGrid().ignoresSafeArea() } }
        .background(theme.page.ignoresSafeArea())
    }

    @ViewBuilder private var header: some View {
        switch theme.kind {
        case .glass:
            Text("Favorites").font(.title2.bold()).foregroundStyle(theme.text)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14).padding(.top, 28).padding(.bottom, 10)
        case .nothing:
            TimelineView(.everyMinute) { now in
                VStack(spacing: 6) {
                    DotClock(date: now.date)
                    HStack(spacing: 8) {
                        Circle().fill(theme.accent).frame(width: 7, height: 7)
                        Text(now.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                            .font(theme.label(.footnote)).textCase(.uppercase).foregroundStyle(theme.secondary)
                    }
                }.accessibilityElement(children: .combine)
            }.padding(.bottom, 40)
        case .helium, .material:
            EmptyView()
        }
    }

    private func tile(_ page: Page) -> some View {
        let size: CGFloat = theme.kind == .helium ? 46 : 60
        return Button { open(page.url) } label: {
            VStack(spacing: 8) {
                SiteIcon(image: browser.icon(page.url), url: page.url, size: size * 0.6)
                    .frame(width: size, height: size)
                    .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.kind == .nothing ? size / 2 : theme.tileRadius))
                Text(page.label).font(theme.font(.caption)).foregroundStyle(theme.secondary).lineLimit(1)
                    .padding(.horizontal, 6)
            }.frame(width: 88, height: 104).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button("Open in New Tab", systemImage: "plus.square") {
                if let url = URL(string: page.url) { browser.newTab(browser.tab.private, request: URLRequest(url: url)) }
            }
            if browser.session.bookmarks.contains(where: { $0.url == page.url }) {
                Button("Remove Bookmark", systemImage: "star.slash", role: .destructive) {
                    browser.send(["op": "remove", "url": page.url])
                }
            }
        }
    }
}

/// Nothing's dot matrix, faint enough to read over.
private struct DotGrid: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for x in stride(from: CGFloat(7), to: size.width, by: 14) {
                for y in stride(from: CGFloat(7), to: size.height, by: 14) {
                    dots.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                }
            }
            context.fill(dots, with: .color(theme.outline))
        }.accessibilityHidden(true)
    }
}

struct IncognitoPage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "sunglasses.fill").font(.system(size: 34)).foregroundStyle(theme.text)
                    .frame(width: 72, height: 72).background(theme.tile, in: Circle())
                    .frame(maxWidth: .infinity).accessibilityHidden(true)
                Text("You’ve gone Incognito").font(theme.font(.title2, .medium)).foregroundStyle(theme.text)
                Text("""
                Helium will not save anything about your browsing in Incognito, but downloads will stick around. \
                Your browsing won’t leave any traces on this device, and other users won’t be able to see your activity.
                """)
                list("Helium won’t save:", ["Your browsing history", "Cookies and site data", "Information entered in forms"])
                list("Your activity might still be visible to:",
                     ["Websites you visit", "Your employer or school", "Your internet service provider"])
            }
            .font(theme.font(.subheadline)).foregroundStyle(theme.secondary).lineSpacing(3)
            .frame(maxWidth: 600, alignment: .leading).padding(24).padding(.top, 24)
            .frame(maxWidth: .infinity)
        }.background(theme.page.ignoresSafeArea())
    }

    private func list(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(theme.text)
            ForEach(items, id: \.self) { Text("•  \($0)") }
        }
    }
}

/// The time in dots. The colon is drawn here because the font's own runs together at this weight.
private struct DotClock: View {
    let date: Date
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .largeTitle) private var dot: CGFloat = 9

    var body: some View {
        let time = date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        let parts = time.split { !$0.isNumber }
        HStack(spacing: dot) {
            ForEach(parts.indices, id: \.self) { index in
                if index > 0 {
                    VStack(spacing: dot * 2) {
                        Rectangle().frame(width: dot, height: dot)
                        Rectangle().frame(width: dot, height: dot)
                    }
                }
                Text(parts[index]).font(.custom("Doto-Black", size: 84, relativeTo: .largeTitle)).lineLimit(1)
            }
        }
        .foregroundStyle(theme.text).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore).accessibilityLabel(time)
    }
}
