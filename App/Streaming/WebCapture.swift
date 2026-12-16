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
/// ReplayKit captures this app's own screen (iOS asks the user first, and shows the recording indicator).
/// The video on the page, or the whole page, is cut out and handed to `VideoFrameSource`.
/// Protected video (Netflix and similar) stays black: iOS hides it from any capture.
@MainActor
@Observable
final class WebCapture {
    enum Area: String, CaseIterable, Codable {
        /// The video when the page has one playing, otherwise the page.
        case automatic
        case page
    }

    private(set) var running = false
    private(set) var failure: String?
    /// True while a video on the page is being shown.
    private(set) var showingVideo = false
    var area: Area = Area(rawValue: UserDefaults.standard.string(forKey: "webCaptureArea") ?? "") ?? .automatic {
        didSet { UserDefaults.standard.set(area.rawValue, forKey: "webCaptureArea") }
    }

    @ObservationIgnored nonisolated let feed = CaptureFeed()
    @ObservationIgnored private var tracking: Task<Void, Never>?
    @ObservationIgnored private weak var webView: WKWebView?

    func start(_ webView: WKWebView) {
        self.webView = webView
        guard !running else { return }
        failure = nil
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            failure = tr("Screen capture is not available right now.", "التقاط الشاشة غير متاح الآن.")
            return
        }
        recorder.isMicrophoneEnabled = false
        let feed = feed
        feed.reset()
        running = true
        let app = AppState.shared
        app.player.pause()
        app.player.frames.live = self
        app.display.show(.video)
        track()
        // ReplayKit calls these on its own threads.
        recorder.startCapture(handler: { @Sendable sample, type, _ in
            guard type == .video, let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
            feed.receive(pixels)
        }, completionHandler: { @Sendable error in
            guard let error else { return }
            let message = (error as NSError).code == RPRecordingErrorCode.userDeclined.rawValue
                ? tr("Allow screen recording to show the page on the glasses.",
                     "اسمح بتسجيل الشاشة لعرض الصفحة على النظارة.")
                : error.localizedDescription
            Task { @MainActor in AppState.shared.browser.capture.stopped(message) }
        })
    }

    func stop() {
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
        RPScreenRecorder.shared().stopCapture(handler: nil)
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
        feed.set(CaptureFeed.Region(interface: rect, interfaceSize: screen.bounds.size, fixed: fixed,
                                    fixedSize: screen.fixedCoordinateSpace.bounds.size, turns: turns))
    }

    private static func fit(_ size: CGSize, in box: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, box.width > 0, box.height > 0 else { return box }
        let scale = min(box.width / size.width, box.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: box.midX - width / 2, y: box.midY - height / 2, width: width, height: height)
    }
}

/// Cuts each captured screen down to the wanted area, on ReplayKit's thread.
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
    private var region: Region?
    private var format = kCVPixelFormatType_32BGRA
    private var latest: Picture?
    private var serial = 0
    private var lastTime = 0.0
    private var session: VTPixelTransferSession?
    private var pools = PoolCache()

    init() {
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
        if let session {
            VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_ScalingMode,
                                 value: kVTScalingMode_CropSourceToCleanAperture)
        }
    }

    func reset() {
        lock.withLock {
            latest = nil
            region = nil
        }
    }

    func set(_ region: Region) {
        lock.withLock { self.region = region }
    }

    /// 4:2:0 for the AI stages, BGRA otherwise.
    func setFormat(_ format: OSType) {
        lock.withLock { self.format = format }
    }

    func newest(after serial: Int) -> Picture? {
        lock.withLock { latest.flatMap { $0.serial > serial ? $0 : nil } }
    }

    func receive(_ source: CVPixelBuffer) {
        let now = CACurrentMediaTime()
        let (region, format) = lock.withLock { (self.region, self.format) }
        // Never more than 60 a second.
        guard let region, let session, now - lastTime > 1.0 / 62 else { return }
        lastTime = now
        let width = Double(CVPixelBufferGetWidth(source)), height = Double(CVPixelBufferGetHeight(source))

        // ReplayKit gives the screen either as the phone is held or in its fixed portrait layout.
        // When it matches the shape of the turned screen, nothing needs turning.
        let interfaceShape = region.interfaceSize.width > region.interfaceSize.height
        let useInterface = region.turns == 0 || (width > height) == interfaceShape
        let (rect, size, turns) = useInterface
            ? (region.interface, region.interfaceSize, UInt32(0))
            : (region.fixed, region.fixedSize, region.turns)
        let scale = width / size.width
        var crop = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
            .intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
        crop.size.width -= crop.width.truncatingRemainder(dividingBy: 2)
        crop.size.height -= crop.height.truncatingRemainder(dividingBy: 2)
        guard crop.width >= 32, crop.height >= 32 else { return }

        // Up to 1920 on the long side; the upscaler works best from the source size.
        let limit = 1920.0 / max(crop.width, crop.height)
        let factor = min(limit, 1)
        let outWidth = Int(crop.width * factor) & ~1, outHeight = Int(crop.height * factor) & ~1
        guard let pool = pools.get(width: outWidth, height: outHeight, format: format),
              let destination = PixelBuffers.make(from: pool) else { return }
        // The wanted area is marked as the clean aperture, which the transfer session crops to.
        let aperture: [CFString: Any] = [
            kCVImageBufferCleanApertureWidthKey: crop.width,
            kCVImageBufferCleanApertureHeightKey: crop.height,
            kCVImageBufferCleanApertureHorizontalOffsetKey: crop.midX - width / 2,
            kCVImageBufferCleanApertureVerticalOffsetKey: crop.midY - height / 2
        ]
        CVBufferSetAttachment(source, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldNotPropagate)
        guard VTPixelTransferSessionTransferImage(session, from: source, to: destination) == noErr else { return }
        lock.withLock {
            serial += 1
            latest = Picture(buffer: destination, time: now, serial: serial, rotation: turns)
        }
    }
}
