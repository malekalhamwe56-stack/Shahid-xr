import Observation
import ShahidCore
import UIKit
import WebKit

/// Tabs, history, favorites and workspaces of the Streaming Hub.
@MainActor
@Observable
final class BrowserModel {
    private(set) var session: BrowserSession
    private(set) var history: History
    private(set) var bookmarks: Bookmarks
    private(set) var workspaces: [Workspace]
    /// Web views currently in memory; other tabs reload when selected.
    private var live: [UUID: WebTab] = [:]
    var appUnavailable = false

    static let maximumLiveViews = 4

    @ObservationIgnored private var recent: [UUID] = []
    @ObservationIgnored private let sessionStore = JSONStore<BrowserSession>(directory: Storage.directory,
                                                                             name: "session")
    @ObservationIgnored private let historyStore = JSONStore<History>(directory: Storage.directory, name: "history")
    @ObservationIgnored private let bookmarkStore = JSONStore<Bookmarks>(directory: Storage.directory,
                                                                         name: "bookmarks")
    @ObservationIgnored private let workspaceStore = JSONStore<[Workspace]>(directory: Storage.directory,
                                                                            name: "workspaces")

    init() {
        session = JSONStore<BrowserSession>(directory: Storage.directory, name: "session").load() ?? BrowserSession()
        history = JSONStore<History>(directory: Storage.directory, name: "history").load() ?? History()
        bookmarks = JSONStore<Bookmarks>(directory: Storage.directory, name: "bookmarks").load() ?? Bookmarks()
        workspaces = JSONStore<[Workspace]>(directory: Storage.directory, name: "workspaces").load() ?? []
    }

    /// Sends the active tab to the glasses through the picture and cinema processing.
    let capture = WebCapture()

    var activeTab: WebTab? { session.selectedID.flatMap { live[$0] } }

    func webView(for id: UUID) -> WKWebView? { live[id]?.webView }

    /// Creates the selected tab's web view if needed. Called when the hub appears and after selection.
    func restore() {
        if session.tabs.isEmpty { session.open(TabState()) }
        guard let state = session.selected else { return }
        recent.removeAll { $0 == state.id }
        recent.append(state.id)
        guard live[state.id] == nil else { return }

        let tab = WebTab(id: state.id, desktopMode: state.desktopMode)
        tab.onChange = { [weak self] tab in
            self?.session.update(tab.id, url: tab.url, title: tab.title)
        }
        tab.onLook = { [weak self] message in
            guard let self, case .web(let id) = AppState.shared.display.content, id == tab.id else { return }
            videoFill = message == "fill"
        }
        tab.onFinish = { [weak self] tab in
            self?.pushLook(to: tab)
            guard let self, let url = tab.url else { return }
            history.record(url, title: tab.title)
            historyStore.save(history)
            save()
        }
        tab.onNewWindow = { [weak self] url in self?.newTab(url) }
        live[state.id] = tab
        if let url = state.url { tab.load(url) }
        trim(to: Self.maximumLiveViews)
    }

    func newTab(_ url: URL? = nil, desktopMode: Bool = false) {
        leaveTheater()
        if let evicted = session.open(TabState(url: url, desktopMode: desktopMode)) { discard(evicted) }
        restore()
        save()
    }

    func select(_ id: UUID) {
        leaveTheater()
        session.select(id)
        restore()
        save()
    }

    func close(_ id: UUID) {
        if AppState.shared.display.content == .web(id) { leaveTheater() }
        discard(id)
        session.close(id)
        restore()
        save()
    }

    /// Loads in the current tab, or in a new one when there is none.
    func open(_ url: URL, desktopMode: Bool = false) {
        restore()
        guard let tab = activeTab else { return }
        tab.desktopMode = desktopMode
        session.update(tab.id, url: url, title: "", desktopMode: desktopMode)
        tab.load(url)
        save()
    }

    func submit(_ address: String) {
        if let url = AddressInput.url(from: address) { open(url, desktopMode: activeTab?.desktopMode ?? false) }
    }

    /// Back to the start page of the current tab.
    func showStartPage() {
        guard let id = session.selectedID else { return }
        close(id)
        newTab()
    }

    func toggleDesktopMode() {
        guard let tab = activeTab else { return }
        tab.desktopMode.toggle()
        session.update(tab.id, desktopMode: tab.desktopMode)
        tab.webView.reload()
        save()
    }

    /// Official app first: universal link, then the app's URL scheme.
    func openApp(_ service: StreamingService) {
        UIApplication.shared.open(service.web, options: [.universalLinksOnly: true]) { [weak self] opened in
            guard !opened else { return }
            UIApplication.shared.open(service.appScheme, options: [:]) { [weak self] launched in
                if !launched { self?.appUnavailable = true }
            }
        }
    }

    func toggleBookmark() {
        guard let tab = activeTab, let url = tab.url else { return }
        bookmarks.toggle(url, title: tab.title)
        bookmarkStore.save(bookmarks)
    }

    func removeBookmark(_ url: URL) {
        bookmarks.remove(url)
        bookmarkStore.save(bookmarks)
    }

    func removeHistory(_ url: URL) {
        history.remove(url)
        historyStore.save(history)
    }

    func clearHistory() {
        history.clear()
        historyStore.save(history)
    }

    /// Signs out of every site: cookies, caches and local storage.
    func clearWebsiteData() async {
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func saveWorkspace(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let workspace = Workspace(name: trimmed, tabs: session.tabs)
        guard !trimmed.isEmpty, !workspace.pages.isEmpty else { return }
        workspaces.append(workspace)
        workspaceStore.save(workspaces)
    }

    func openWorkspace(_ workspace: Workspace) {
        leaveTheater()
        live = [:]
        recent = []
        session = workspace.makeSession()
        restore()
        save()
    }

    func deleteWorkspace(_ workspace: Workspace) {
        workspaces.removeAll { $0.id == workspace.id }
        workspaceStore.save(workspaces)
    }

    func save() { sessionStore.save(session) }

    func leaveTheater() {
        let display = AppState.shared.display
        guard case .web(let id) = display.content else { return }
        live[id]?.webView.evaluateJavaScript(RemoteScript.restoreVideo, completionHandler: nil)
        videoFill = false
        display.show(.mirror)
        pushLook()
    }

    /// The direct way (as in NEBULA XR): the page itself on the glasses, with the picture settings as a filter.
    func showDirect() {
        guard let id = session.selectedID else { return }
        capture.stop()
        videoFill = false
        AppState.shared.display.show(.web(id))
        pushLook()
    }

    /// The video fills the glasses, like a full screen. Set by the page's own full-screen button too.
    var videoFill = false {
        didSet { if videoFill != oldValue { pushLook() } }
    }

    /// Sends the direct mode's state to every open page.
    func pushLook() {
        for tab in live.values { pushLook(to: tab) }
    }

    private func pushLook(to tab: WebTab) {
        var state = WebLook.State()
        if case .web(let id) = AppState.shared.display.content, id == tab.id {
            state.external = true
            state.fill = videoFill
            state.filter = WebLook.filter(AppState.shared.enhance.settings)
        }
        tab.webView.evaluateJavaScript(WebLook.apply(state), completionHandler: nil)
    }

    func discardBackgroundTabs() { trim(to: 1) }

    private func trim(to limit: Int) {
        var protected: Set<UUID> = []
        if let selected = session.selectedID { protected.insert(selected) }
        if case .web(let id) = AppState.shared.display.content { protected.insert(id) }
        for id in recent where live.count > limit && !protected.contains(id) {
            discard(id)
        }
    }

    private func discard(_ id: UUID) {
        live[id]?.webView.stopLoading()
        live[id]?.webView.removeFromSuperview()
        live[id] = nil
        recent.removeAll { $0 == id }
    }
}
