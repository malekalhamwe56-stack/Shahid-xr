import Observation
import UIKit
import WebKit

/// One live web view and its navigation state.
@MainActor
@Observable
final class WebTab: NSObject, WKNavigationDelegate, WKUIDelegate {
    let id: UUID
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var progress = 0.0
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var failure: String?
    var desktopMode: Bool

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored var onChange: ((WebTab) -> Void)?
    @ObservationIgnored var onFinish: ((WebTab) -> Void)?
    @ObservationIgnored var onNewWindow: ((URL) -> Void)?
    /// "fill" or "unfill" from the page's own full-screen button while it is on the glasses.
    @ObservationIgnored var onLook: ((String) -> Void)?
    @ObservationIgnored private let messages = WebLookMessages()

    init(id: UUID, desktopMode: Bool) {
        self.id = id
        self.desktopMode = desktopMode
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The iOS video player handles full screen; element full screen left the picture black on iPhone.
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.userContentController.addUserScript(
            WKUserScript(source: WebLook.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.add(messages, name: "shahidLook")
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        messages.handler = { [weak self] text in self?.onLook?(text) }

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .black

        observations = [
            webView.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.estimatedProgress) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.canGoForward) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } }
        ]
    }

    func load(_ url: URL) {
        failure = nil
        self.url = url
        webView.load(URLRequest(url: url))
    }

    private func sync() {
        if let current = webView.url { url = current }
        title = webView.title ?? ""
        progress = webView.estimatedProgress
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        onChange?(self)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = desktopMode ? .desktop : .recommended
        if let target = navigationAction.request.url, let scheme = target.scheme?.lowercased(),
           !["http", "https", "about", "blob", "data"].contains(scheme) {
            // Other apps are only opened when the user tapped a link.
            if navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(target, options: [:], completionHandler: nil)
            }
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failure = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        sync()
        onFinish?(self)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: any Error) {
        let code = (error as NSError).code
        // Cancelled and "handled by another player" are not failures.
        if code != NSURLErrorCancelled, code != 102, code != 204 {
            failure = error.localizedDescription
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let target = navigationAction.request.url {
            onNewWindow?(target)
        }
        return nil
    }

    /// Sites get no camera or microphone.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}
