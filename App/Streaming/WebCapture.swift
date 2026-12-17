import CoreMedia
import Observation
import QuartzCore
import ReplayKit
import ShahidCore
import UIKit
import VideoToolbox
import WebKit

/// Sends a browser tab to the glasses through the same picture, AI and cinema processing as local videos.
///
/// The iOS screen broadcast (the ShahidBroadcast extension) sees the screen including the page's video,
/// which WebKit plays in another process that in-app capture cannot see. The app tells the extension where the
/// video or page is; the extension sends that part back over the phone's loopback connection, into
/// `VideoFrameSource`. Protected video (Netflix and similar) stays black: iOS hides it from any capture.
@MainActor
@Observable
final class WebCapture {
    enum Area: String, CaseIterable, Codable {
        /// The video when the page has one playing, otherwise the page.
        case automatic
        case page
    }

    /// Showing the browser on the glasses, or waiting for the broadcast to start.
    private(set) var running = false
    /// The broadcast is sending pictures.
    private(set) var connected = false
    private(set) var failure: String?
    /// True while a video on the page is being shown.
    private(set) var showingVideo = false
    var area: Area = Area(rawValue: UserDefaults.standard.string(forKey: "webCaptureArea") ?? "") ?? .automatic {
        didSet { UserDefaults.standard.set(area.rawValue, forKey: "webCaptureArea") }
    }

    @ObservationIgnored nonisolated let feed = CaptureFeed()
    @ObservationIgnored nonisolated let receiver: BroadcastReceiver
    @ObservationIgnored private var picker: RPSystemBroadcastPickerView?

    init() {
        receiver = BroadcastReceiver(feed: feed)
        receiver.onChange = { connected in
            Task { @MainActor in AppState.shared.browser.capture.linkChanged(connected) }
        }
        // Ready before the user starts a broadcast, so the extension finds the app.
        receiver.start()
    }
    @ObservationIgnored private var tracking: Task<Void, Never>?
    @ObservationIgnored private weak var webView: WKWebView?

    func start(_ webView: WKWebView) {
        self.webView = webView
        guard !running else { return }
        failure = nil
        feed.reset()
        receiver.start()
        running = true
        let app = AppState.shared
        app.player.pause()
        app.player.frames.live = self
        app.display.show(.video)
        track()
        if !connected { askForBroadcast() }
    }

    /// Opens the iOS broadcast sheet with this app's extension chosen; the user taps Start Broadcast.
    func askForBroadcast() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow else { return }
        picker?.removeFromSuperview()
        let new = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        new.preferredExtension = "com.malekalhamwe.shahidxr.broadcast"
        new.showsMicrophoneButton = false
        new.alpha = 0.02
        window.addSubview(new)
        picker = new
        func buttons(in view: UIView) -> [UIButton] {
            view.subviews.flatMap { ($0 as? UIButton).map { [$0] } ?? buttons(in: $0) }
        }
        buttons(in: new).first?.sendActions(for: .touchUpInside)
    }

    fileprivate func linkChanged(_ link: Bool) {
        connected = link
        if link {
            failure = nil
        } else if running {
            stopped(tr("The screen broadcast stopped.", "توقف بث الشاشة."))
        }
    }

    func stop() {
        receiver.sendStop()
        guard running else { return }
        stopped(nil)
    }

    fileprivate func stopped(_ message: String?) {
        failure = message
        guard running else { return }
        running = false
        showingVideo = false
        tracking?.cancel()
        tracking = nil
        picker?.removeFromSuperview()
        picker = nil
        let app = AppState.shared
        if app.player.frames.live === self { app.player.frames.live = nil }
        if app.display.content == .video { app.display.show(app.player.current == nil ? .mirror : .video) }
    }

    /// Follows where the video sits on the page as the user scrolls, rotates or goes full screen.
    private func track() {
        tracking?.cancel()
        tracking = Task { [weak self] in
            while !Task.isCancelled {
                await self?.measure()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private static let script = """
    (() => {
      const all = [...document.querySelectorAll('video')]
        .filter(v => v.readyState > 1 && v.videoWidth > 0 && (v.webkitDisplayingFullscreen || v.clientWidth > 80));
      all.sort((a, b) => (b.paused ? 0 : 1) - (a.paused ? 0 : 1) || b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight);
      const v = all[0];
      if (!v) return null;
      const r = v.getBoundingClientRect(), vv = window.visualViewport;
      return [r.left - vv.offsetLeft, r.top - vv.offsetTop, r.width, r.height, vv.scale,
              v.videoWidth, v.videoHeight, v.webkitDisplayingFullscreen ? 1 : 0];
    })()
    """

    private func measure() async {
        guard let webView, let window = webView.window, let screen = window.windowScene?.screen else { return }
        var video: [Double]?
        if area == .automatic {
            video = (try? await webView.evaluateJavaScript(Self.script)) as? [Double]
        }
        let space = screen.coordinateSpace
        var rect = webView.convert(webView.bounds, to: space)
        showingVideo = false
        if let video, video.count == 8 {
            let size = CGSize(width: video[5], height: video[6])
            if video[7] == 1 {
                // The iOS full-screen player: the video fills the screen, keeping its shape.
                rect = Self.fit(size, in: screen.bounds)
                showingVideo = true
            } else {
                let element = CGRect(x: video[0] * video[4], y: video[1] * video[4],
                                     width: video[2] * video[4], height: video[3] * video[4])
                let onScreen = webView.convert(Self.fit(size, in: element), to: space)
                    .intersection(rect)
                if onScreen.width > 40, onScreen.height > 40 {
                    rect = onScreen
                    showingVideo = true
                }
            }
        }
        let fixed = space.convert(rect, to: screen.fixedCoordinateSpace)
        // Where "down" on screen points in the fixed portrait space tells the turn needed.
        let origin = space.convert(CGPoint.zero, to: screen.fixedCoordinateSpace)
        let down = space.convert(CGPoint(x: 0, y: 1), to: screen.fixedCoordinateSpace)
        let dx = down.x - origin.x, dy = down.y - origin.y
        let turns: UInt32 = abs(dx) > abs(dy) ? (dx > 0 ? 1 : 3) : (dy > 0 ? 0 : 2)
        receiver.send(CaptureFeed.Region(interface: rect, interfaceSize: screen.bounds.size, fixed: fixed,
                                    fixedSize: screen.fixedCoordinateSpace.bounds.size, turns: turns))
    }

    private static func fit(_ size: CGSize, in box: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, box.width > 0, box.height > 0 else { return box }
        let scale = min(box.width / size.width, box.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: box.midX - width / 2, y: box.midY - height / 2, width: width, height: height)
    }
}

/// The newest picture from the broadcast, in the format the pipeline wants.
final class CaptureFeed: @unchecked Sendable {
    struct Region {
        var interface: CGRect
        var interfaceSize: CGSize
        var fixed: CGRect
        var fixedSize: CGSize
        var turns: UInt32
    }

    struct Picture {
        let buffer: CVPixelBuffer
        let time: Double
        let serial: Int
        /// Clockwise quarter turns that make it upright.
        let rotation: UInt32
    }

    private let lock = NSLock()
    private var format = kCVPixelFormatType_32BGRA
    private var latest: Picture?
    private var serial = 0
    private var session: VTPixelTransferSession?
    private var pools = PoolCache()

    init() {
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
    }

    func reset() {
        lock.withLock { latest = nil }
    }

    /// 4:2:0 for the AI stages, BGRA otherwise.
    func setFormat(_ format: OSType) {
        lock.withLock { self.format = format }
    }

    func newest(after serial: Int) -> Picture? {
        lock.withLock { latest.flatMap { $0.serial > serial ? $0 : nil } }
    }

    /// A picture from the broadcast, already cut out, turned into the format the pipeline wants.
    func accept(_ source: CVPixelBuffer, time: Double, rotation: UInt32) {
        let format = lock.withLock { self.format }
        guard let session else { return }
        let width = CVPixelBufferGetWidth(source), height = CVPixelBufferGetHeight(source)
        guard let pool = pools.get(width: width, height: height, format: format),
              let destination = PixelBuffers.make(from: pool),
              VTPixelTransferSessionTransferImage(session, from: source, to: destination) == noErr else { return }
        lock.withLock {
            serial += 1
            latest = Picture(buffer: destination, time: CACurrentMediaTime(), serial: serial, rotation: rotation)
        }
    }
}
