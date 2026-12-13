import MetalKit
import Observation
import ShahidCore
import UIKit
import WebKit

enum ExternalContent: Equatable {
    /// We draw nothing, so iOS mirrors the iPhone.
    case mirror
    case video
    case web(UUID)
    case pattern(TestPattern)
}

/// What iOS reports about the connected display. Nothing is assumed.
struct DisplayInfo: Equatable {
    let points: CGSize
    let nativeBounds: CGSize
    let nativeScale: CGFloat
    let currentMode: CGSize?
    let availableModes: [CGSize]
    let maximumFPS: Int

    @MainActor
    init(screen: UIScreen) {
        points = screen.bounds.size
        nativeBounds = screen.nativeBounds.size
        nativeScale = screen.nativeScale
        currentMode = screen.currentMode?.size
        availableModes = screen.availableModes.map(\.size)
        maximumFPS = screen.maximumFramesPerSecond
    }

    var pixels: CGSize {
        CGSize(width: points.width * nativeScale, height: points.height * nativeScale)
    }

    var headline: String {
        "\(Int(pixels.width)) × \(Int(pixels.height)) px · \(maximumFPS) Hz"
    }

    var report: String {
        func text(_ size: CGSize?) -> String {
            guard let size else { return "n/a" }
            return "\(Int(size.width))x\(Int(size.height))"
        }
        return """
        Rendered: \(text(pixels)), points: \(text(points)), scale: \(nativeScale)
        nativeBounds: \(text(nativeBounds)), current mode: \(text(currentMode))
        Available modes: \(availableModes.map { text($0) }.joined(separator: ", "))
        Maximum FPS: \(maximumFPS)
        """
    }
}

/// Owns the window on the glasses and decides what it shows.
@MainActor
@Observable
final class DisplayModel {
    private(set) var info: DisplayInfo?
    private(set) var content: ExternalContent = .mirror
    /// Remote-control pointer on the glasses, 0...1 in both directions.
    private(set) var cursor = CGPoint(x: 0.5, y: 0.5)

    @ObservationIgnored private var scene: UIWindowScene?
    @ObservationIgnored private var window: UIWindow?

    var isConnected: Bool { info != nil }

    func connect(_ windowScene: UIWindowScene) {
        scene = windowScene
        // The default compensation rescales the picture, which would break pixel alignment.
        windowScene.screen.overscanCompensation = UIScreen.OverscanCompensation.none
        let info = DisplayInfo(screen: windowScene.screen)
        self.info = info
        AppState.shared.stats.reset(refreshRate: info.maximumFPS)
        if content == .mirror, AppState.shared.player.current != nil {
            content = .video
        }
        rebuild()
    }

    func disconnect(_ disconnected: UIScene) {
        guard disconnected === scene else { return }
        clearWindow()
        scene = nil
        info = nil
        content = .mirror
    }

    /// Without glasses the choice is remembered for video and patterns only.
    func show(_ newContent: ExternalContent) {
        if case .web = newContent, scene == nil { return }
        guard newContent != content else { return }
        clearWindow()
        content = newContent
        rebuild()
    }

    func moveCursor(by delta: CGSize) {
        cursor = CGPoint(x: min(max(cursor.x + delta.width, 0), 1),
                         y: min(max(cursor.y + delta.height, 0), 1))
        (window?.rootViewController as? WebTheaterViewController)?.showCursor(at: cursor)
    }

    private func clearWindow() {
        (window?.rootViewController as? WebTheaterViewController)?.releaseWebView()
        window?.isHidden = true
        window = nil
    }

    private func rebuild() {
        guard let scene, let controller = makeController() else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }

    private func makeController() -> UIViewController? {
        let app = AppState.shared
        switch content {
        case .mirror:
            return nil
        case .video:
            return MetalViewController(app: app) { _ in
                guard let texture = app.player.frames.texture() else { return nil }
                return RenderInput(texture: texture, rotation: app.player.rotation, setup: app.player.setup)
            }
        case .pattern(let pattern):
            var cached: (size: CGSize, texture: any MTLTexture)?
            return MetalViewController(app: app) { size in
                if cached?.size != size, let core = MetalCore.shared,
                   let texture = PatternRenderer.texture(for: pattern, width: Int(size.width),
                                                         height: Int(size.height), core: core) {
                    cached = (size, texture)
                }
                return cached.map { RenderInput(texture: $0.texture, rotation: 0, setup: ScreenSetup()) }
            }
        case .web(let id):
            guard let webView = app.browser.webView(for: id) else { return nil }
            return WebTheaterViewController(webView: webView)
        }
    }
}
