import SwiftUI

/// Helium's new tab page is only a centered grid of shortcuts, with a customize button in the corner.
struct NewTabPage: View {
    @ObservedObject var browser: Browser
    let customize: () -> Void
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
                    ForEach(Array(stride(from: 0, to: pages.count, by: columns)), id: \.self) { start in
                        HStack(spacing: 0) {
                            ForEach(pages[start..<min(start + columns, pages.count)]) { tile($0) }
                        }
                    }
                }.frame(maxWidth: .infinity, minHeight: area.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .overlay(alignment: .bottomTrailing) {
            Button("Customize", systemImage: "pencil", action: customize)
                .labelStyle(.iconOnly).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
                .frame(width: 32, height: 32).background(Palette.tile, in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
                .padding(.trailing, 10).padding(.bottom, 24)
        }
        .background(Palette.page)
    }

    private func tile(_ page: Page) -> some View {
        Button { browser.go(page.url) } label: {
            VStack(spacing: 10) {
                SiteIcon(image: browser.icon(page.url), url: page.url, size: 30)
                    .frame(width: 46, height: 46)
                    .background(Palette.tile, in: RoundedRectangle(cornerRadius: Metrics.radius))
                Text(page.label).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1).padding(.horizontal, 6)
            }.frame(width: 88, height: 104).contentShape(Rectangle())
        }.buttonStyle(TileStyle())
    }
}

private struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Palette.highlight : .clear,
                                       in: RoundedRectangle(cornerRadius: 10))
    }
}

struct IncognitoPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "sunglasses.fill").font(.system(size: 34)).foregroundStyle(Palette.text)
                    .frame(width: 72, height: 72).background(Palette.field, in: Circle())
                    .frame(maxWidth: .infinity).accessibilityHidden(true)
                Text("You’ve gone Incognito").font(.title2).foregroundStyle(Palette.text)
                Text("""
                Helium will not save anything about your browsing in Incognito, but downloads will stick around. \
                Your browsing won’t leave any traces on this device, and other users won’t be able to see your activity.
                """)
                list("Helium won’t save:", ["Your browsing history", "Cookies and site data", "Information entered in forms"])
                list("Your activity might still be visible to:",
                     ["Websites you visit", "Your employer or school", "Your internet service provider"])
            }
            .font(.subheadline).foregroundStyle(Palette.secondary).lineSpacing(3)
            .frame(maxWidth: 600, alignment: .leading).padding(24).padding(.top, 24)
            .frame(maxWidth: .infinity)
        }.background(Palette.page)
    }

    private func list(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(Palette.text)
            ForEach(items, id: \.self) { Text("•  \($0)") }
        }
    }
}
