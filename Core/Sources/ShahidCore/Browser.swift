import Foundation

/// Turns what the user typed in the address bar into a URL: a web address or a search.
public enum AddressInput {
    public static func url(from raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https", url.host != nil {
            return url
        }
        if looksLikeHost(text), let url = URL(string: "https://" + text) {
            return url
        }
        var components = URLComponents(string: "https://duckduckgo.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: text)]
        return components?.url
    }

    private static func looksLikeHost(_ text: String) -> Bool {
        guard !text.contains(" ") else { return false }
        let host = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return false }
        guard let suffix = labels.last?.split(separator: ":").first else { return false }
        return suffix.count >= 2 && suffix.allSatisfy(\.isLetter)
    }
}

public struct TabState: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var url: URL?
    public var title: String
    public var desktopMode: Bool

    public init(id: UUID = UUID(), url: URL? = nil, title: String = "", desktopMode: Bool = false) {
        self.id = id
        self.url = url
        self.title = title
        self.desktopMode = desktopMode
    }
}

/// The open tabs. Saved to disk so a session can be restored.
public struct BrowserSession: Codable, Sendable, Equatable {
    public static let maximumTabs = 12

    public private(set) var tabs: [TabState]
    public private(set) var selectedID: UUID?

    public init(tabs: [TabState] = [], selectedID: UUID? = nil) {
        self.tabs = Array(tabs.prefix(Self.maximumTabs))
        self.selectedID = self.tabs.contains(where: { $0.id == selectedID }) ? selectedID : self.tabs.first?.id
    }

    public var selected: TabState? { tabs.first { $0.id == selectedID } }

    /// Opens and selects a tab. When the limit is reached the oldest other tab is closed.
    @discardableResult
    public mutating func open(_ tab: TabState) -> UUID? {
        var evicted: UUID?
        if tabs.count >= Self.maximumTabs,
           let index = tabs.firstIndex(where: { $0.id != selectedID }) {
            evicted = tabs.remove(at: index).id
        }
        tabs.append(tab)
        selectedID = tab.id
        return evicted
    }

    public mutating func select(_ id: UUID) {
        if tabs.contains(where: { $0.id == id }) { selectedID = id }
    }

    /// Closing the selected tab selects its right-hand neighbour, else the left one.
    public mutating func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        guard selectedID == id else { return }
        selectedID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
    }

    public mutating func update(_ id: UUID, url: URL? = nil, title: String? = nil, desktopMode: Bool? = nil) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if let url { tabs[index].url = url }
        if let title { tabs[index].title = title }
        if let desktopMode { tabs[index].desktopMode = desktopMode }
    }
}

public struct PageRecord: Codable, Sendable, Equatable, Identifiable {
    public var url: URL
    public var title: String
    public var date: Date
    public var id: URL { url }

    public init(url: URL, title: String, date: Date = Date()) {
        self.url = url
        self.title = title
        self.date = date
    }
}

/// Most recent first, one entry per address, bounded.
public struct History: Codable, Sendable, Equatable {
    public static let limit = 500
    public private(set) var entries: [PageRecord] = []

    public init() {}

    public mutating func record(_ url: URL, title: String, date: Date = Date()) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        var name = title
        if let index = entries.firstIndex(where: { $0.url == url }) {
            if name.isEmpty { name = entries[index].title }
            entries.remove(at: index)
        }
        entries.insert(PageRecord(url: url, title: name, date: date), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public mutating func remove(_ url: URL) { entries.removeAll { $0.url == url } }
    public mutating func clear() { entries = [] }
}

public struct Bookmarks: Codable, Sendable, Equatable {
    public private(set) var items: [PageRecord] = []

    public init() {}

    public func contains(_ url: URL) -> Bool { items.contains { $0.url == url } }

    public mutating func toggle(_ url: URL, title: String) {
        if contains(url) {
            remove(url)
        } else {
            items.append(PageRecord(url: url, title: title))
        }
    }

    public mutating func remove(_ url: URL) { items.removeAll { $0.url == url } }
}

/// A named set of tabs: the fallback for "several streaming windows" on one external screen.
public struct Workspace: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var pages: [PageRecord]

    public init(id: UUID = UUID(), name: String, tabs: [TabState]) {
        self.id = id
        self.name = name
        self.pages = tabs.compactMap { tab in
            tab.url.map { PageRecord(url: $0, title: tab.title) }
        }
    }

    public func makeSession() -> BrowserSession {
        BrowserSession(tabs: pages.map { TabState(url: $0.url, title: $0.title) })
    }
}
