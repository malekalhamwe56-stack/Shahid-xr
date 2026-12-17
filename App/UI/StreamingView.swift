import ShahidCore
import SwiftUI
import WebKit

struct StreamingView: View {
    let app: AppState
    @State private var address = ""
    @State private var fullscreen = false
    @State private var showTabs = false
    @State private var showSaved = false
    @State private var showSettings = false
    @State private var choosingGlassesMode = false
    @State private var namingWorkspace = false
    @State private var workspaceName = ""
    @FocusState private var editingAddress: Bool

    private var browser: BrowserModel { app.browser }

    private var theaterActive: Bool {
        guard let id = browser.session.selectedID else { return false }
        return app.display.content == .web(id)
    }

    var body: some View {
        @Bindable var browser = app.browser
        VStack(spacing: 0) {
            if !fullscreen { addressBar }
            if let tab = browser.activeTab {
                if theaterActive {
                    TheaterRemoteView(app: app, tab: tab)
                } else if tab.url == nil {
                    StartPage(app: app)
                } else {
                    page(tab)
                }
            } else {
                Spacer()
            }
            if !fullscreen, browser.capture.running || browser.capture.failure != nil { captureBar }
            if !fullscreen { toolbar }
        }
        .background(Theme.background)
        .toolbar(fullscreen ? .hidden : .visible, for: .tabBar)
        .statusBarHidden(fullscreen)
        .onAppear { browser.restore() }
        .onChange(of: browser.activeTab?.url) { _, url in
            if !editingAddress { address = url?.absoluteString ?? "" }
        }
        .onChange(of: browser.session.selectedID, initial: true) { _, _ in
            address = browser.session.selected?.url?.absoluteString ?? ""
            if browser.capture.running, let tab = browser.activeTab { browser.capture.start(tab.webView) }
        }
        .sheet(isPresented: $showTabs) { TabListView(app: app) }
        .sheet(isPresented: $showSaved) { SavedPagesView(app: app) }
        .sheet(isPresented: $showSettings) { BrowserSettingsView(app: app) }
        .confirmationDialog(tr("Show on the glasses", "العرض على النظارة"), isPresented: $choosingGlassesMode,
                            titleVisibility: .visible) {
            Button(tr("Full processing (screen broadcast)", "معالجة كاملة (بث الشاشة)")) {
                if let tab = browser.activeTab {
                    browser.leaveTheater()
                    browser.capture.start(tab.webView)
                    showSettings = true
                }
            }
            Button(tr("Direct (page on the glasses)", "مباشر (الصفحة على النظارة)")) {
                browser.showDirect()
            }
            Button(tr("Cancel", "إلغاء"), role: .cancel) {}
        } message: {
            Text(verbatim: tr(
                "Full processing applies every setting, upscaling and the cinema, through an iOS screen broadcast. Direct shows the page itself with light and colour settings only.",
                "المعالجة الكاملة تطبّق كل الإعدادات ورفع الدقة والصالة عبر بث الشاشة من iOS. المباشر يعرض الصفحة نفسها مع إعدادات الإضاءة والألوان فقط."))
        }
        .alert("Save workspace", isPresented: $namingWorkspace) {
            TextField("Name", text: $workspaceName)
            Button("Save") { browser.saveWorkspace(named: workspaceName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("That app is not installed", isPresented: $browser.appUnavailable) {
            Button("OK", role: .cancel) {}
        }
    }

    private var addressBar: some View {
        VStack(spacing: 0) {
            TextField("Search or enter address", text: $address)
                .textFieldStyle(.plain)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($editingAddress)
                .submitLabel(.go)
                .onSubmit { browser.submit(address) }
                .padding(10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
                .padding(.vertical, 8)
            if let tab = browser.activeTab, tab.isLoading {
                ProgressView(value: tab.progress).tint(Theme.cyan)
            }
        }
    }

    private func page(_ tab: WebTab) -> some View {
        ZStack(alignment: .topTrailing) {
            WebViewContainer(webView: tab.webView)
                .id(tab.id)
            if let failure = tab.failure {
                Card {
                    Text(verbatim: failure)
                    Button("Reload") {
                        if let url = tab.url { tab.load(url) }
                    }
                }
                .padding()
            }
            if fullscreen {
                Button {
                    fullscreen = false
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(8)
                .accessibilityLabel(Text("Leave full screen"))
            }
        }
    }

    /// What the glasses show while the tab is sent there.
    private var captureBar: some View {
        @Bindable var capture = app.browser.capture
        return VStack(alignment: .leading, spacing: 6) {
            if let failure = capture.failure {
                Text(verbatim: failure).font(.footnote).foregroundStyle(.orange)
            }
            if capture.running, !capture.connected {
                HStack {
                    Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.orange)
                    Text(verbatim: tr("Tap Start Broadcast in the iOS window, then come back here.",
                                      "اضغط «بدء البث» في نافذة iOS ثم ارجع إلى هنا."))
                        .font(.footnote)
                    Spacer()
                    Button(tr("Start broadcast", "ابدأ البث")) { capture.askForBroadcast() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            if capture.running, capture.connected {
                HStack {
                    Image(systemName: "eyeglasses").foregroundStyle(Theme.cyan)
                    Text(verbatim: capture.showingVideo
                         ? tr("Video on the glasses, with your picture and cinema settings",
                              "الفيديو على النظارة مع إعدادات الصورة والسينما")
                         : tr("Page on the glasses", "الصفحة على النظارة"))
                        .font(.footnote)
                    Spacer()
                    Picker(tr("Show", "اعرض"), selection: $capture.area) {
                        Text(verbatim: tr("Video", "الفيديو")).tag(WebCapture.Area.automatic)
                        Text(verbatim: tr("Page", "الصفحة")).tag(WebCapture.Area.page)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                Text(verbatim: tr("Keep this screen open. Protected services such as Netflix stay black.",
                                  "أبقِ هذه الشاشة مفتوحة. الخدمات المحمية مثل نتفليكس تبقى سوداء."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private var toolbar: some View {
        HStack {
            button("chevron.backward", "Back", enabled: browser.activeTab?.canGoBack == true) {
                browser.activeTab?.webView.goBack()
            }
            button("chevron.forward", "Forward", enabled: browser.activeTab?.canGoForward == true) {
                browser.activeTab?.webView.goForward()
            }
            button("square.on.square", "Tabs") { showTabs = true }
            button(browser.capture.running ? "eyeglasses.slash" : "eyeglasses", "Show on glasses",
                   enabled: app.display.isConnected && browser.activeTab?.url != nil) {
                if browser.capture.running {
                    browser.capture.stop()
                } else if theaterActive {
                    browser.leaveTheater()
                } else {
                    choosingGlassesMode = true
                }
            }
            button("slider.horizontal.3", "Picture settings", enabled: browser.activeTab?.url != nil) {
                showSettings = true
            }
            button("arrow.up.left.and.arrow.down.right", "Full screen",
                   enabled: browser.activeTab?.url != nil && !theaterActive) { fullscreen = true }
            menu
        }
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var menu: some View {
        Menu {
            if let url = browser.activeTab?.url {
                Button(browser.bookmarks.contains(url) ? LocalizedStringKey("Remove favorite") : LocalizedStringKey("Add favorite"),
                       systemImage: browser.bookmarks.contains(url) ? "star.fill" : "star") {
                    browser.toggleBookmark()
                }
                Button("Reload", systemImage: "arrow.clockwise") { browser.activeTab?.webView.reload() }
                Button(browser.activeTab?.desktopMode == true ? LocalizedStringKey("Mobile site") : LocalizedStringKey("Desktop site"),
                       systemImage: "desktopcomputer") { browser.toggleDesktopMode() }
                ShareLink(item: url)
                Button("Start page", systemImage: "square.grid.2x2") { browser.showStartPage() }
            }
            Button("Favorites and history", systemImage: "clock") { showSaved = true }
            Button("Save workspace", systemImage: "rectangle.3.group") {
                workspaceName = ""
                namingWorkspace = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .accessibilityLabel(Text("More"))
    }

    private func button(_ icon: String, _ label: LocalizedStringKey, enabled: Bool = true,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(maxWidth: .infinity, minHeight: 32)
        }
        .disabled(!enabled)
        .accessibilityLabel(Text(label))
    }
}

/// Puts an existing web view into the SwiftUI hierarchy, also after it returns from the glasses.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ container: UIView, context: Context) {
        guard webView.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
    }
}
