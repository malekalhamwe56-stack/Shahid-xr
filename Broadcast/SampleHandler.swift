import CoreMedia
import CoreVideo
import Foundation
import Network
import QuartzCore
import ReplayKit
import VideoToolbox

/// The iOS screen broadcast: it sees the whole screen, including video that WebKit plays in its own process
/// (which in-app capture misses). It cuts out the area Shahid XR asks for and sends it to the app over the
/// phone's own loopback connection. Nothing leaves the iPhone. Protected video stays black: iOS hides it.
final class SampleHandler: RPBroadcastSampleHandler, @unchecked Sendable {
    /// Same values as `BroadcastLink` in the app.
    private enum Link {
        static let port: UInt16 = 47_321
        static let frameMagic: UInt32 = 0x5348_5846  // SHXF
        static let regionMagic: UInt32 = 0x5348_5852 // SHXR
        static let regionSize = 48
        static let headerSize = 32
    }

    private struct Region {
        var turns: UInt32
        var interfaceLandscape: Bool
        var fixed: CGRect
        var interface: CGRect
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "shahid.broadcast.link")
    private var connection: NWConnection?
    private var region: Region?
    private var sending = false
    private var lastSend = 0.0
    private var session: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    private var poolKey = ""
    private var ended = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
        if let session {
            VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_ScalingMode,
                                 value: kVTScalingMode_CropSourceToCleanAperture)
        }
        connect()
    }

    override func broadcastFinished() {
        lock.withLock { ended = true }
        connection?.cancel()
    }

    private func connect() {
        guard let port = NWEndpoint.Port(rawValue: Link.port), !lock.withLock({ ended }) else { return }
        let new = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
        new.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                // The app may not be listening yet; try again.
                self?.lock.withLock {
                    self?.region = nil
                    self?.sending = false
                }
                self?.queue.asyncAfter(deadline: .now() + 1) { self?.connect() }
            case .ready:
                self?.receive(on: new)
            default:
                break
            }
        }
        lock.withLock { connection = new }
        new.start(queue: queue)
    }

    private func receive(on link: NWConnection) {
        link.receive(minimumIncompleteLength: Link.regionSize, maximumLength: Link.regionSize) {
            [weak self] data, _, complete, error in
            guard let self else { return }
            if let data, data.count == Link.regionSize { self.read(data) }
            if complete || error != nil {
                link.cancel()
            } else {
                self.receive(on: link)
            }
        }
    }

    private func read(_ data: Data) {
        func word(_ index: Int) -> UInt32 {
            data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self) }
        }
        func number(_ index: Int) -> CGFloat {
            CGFloat(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 16 + index * 4, as: Float32.self) })
        }
        guard word(0) == Link.regionMagic else { return }
        if word(3) == 1 {
            // Stopped from the app.
            finishBroadcastWithError(NSError(domain: "ShahidXR", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Shahid XR stopped showing the screen on the glasses."
            ]))
            return
        }
        let new = Region(turns: word(1), interfaceLandscape: word(2) == 1,
                         fixed: CGRect(x: number(0), y: number(1), width: number(2), height: number(3)),
                         interface: CGRect(x: number(4), y: number(5), width: number(6), height: number(7)))
        lock.withLock { region = new }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video, let source = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = CACurrentMediaTime()
        let (region, busy, link) = lock.withLock { (self.region, sending, connection) }
        // One frame in flight at a time, at most 60 a second.
        guard let region, let link, !busy, now - lastSend > 1.0 / 62, let session else { return }

        let width = Double(CVPixelBufferGetWidth(source)), height = Double(CVPixelBufferGetHeight(source))
        let useInterface = region.turns == 0 || (width > height) == region.interfaceLandscape
        let unit = useInterface ? region.interface : region.fixed
        let turns = useInterface ? 0 : region.turns
        var crop = CGRect(x: unit.minX * width, y: unit.minY * height, width: unit.width * width,
                          height: unit.height * height)
            .intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
        crop.size.width -= crop.width.truncatingRemainder(dividingBy: 2)
        crop.size.height -= crop.height.truncatingRemainder(dividingBy: 2)
        guard crop.width >= 32, crop.height >= 32 else { return }

        let factor = min(1920 / max(crop.width, crop.height), 1)
        let outWidth = Int(crop.width * factor) & ~1, outHeight = Int(crop.height * factor) & ~1
        guard let destination = buffer(width: outWidth, height: outHeight) else { return }
        let aperture: [CFString: Any] = [
            kCVImageBufferCleanApertureWidthKey: crop.width,
            kCVImageBufferCleanApertureHeightKey: crop.height,
            kCVImageBufferCleanApertureHorizontalOffsetKey: crop.midX - width / 2,
            kCVImageBufferCleanApertureVerticalOffsetKey: crop.midY - height / 2
        ]
        CVBufferSetAttachment(source, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldNotPropagate)
        let status = VTPixelTransferSessionTransferImage(session, from: source, to: destination)
        CVBufferRemoveAttachment(source, kCVImageBufferCleanApertureKey)
        guard status == noErr else { return }

        lastSend = now
        let message = pack(destination, time: now, turns: turns)
        lock.withLock { sending = true }
        link.send(content: message, completion: .contentProcessed { [weak self] _ in
            self?.lock.withLock { self?.sending = false }
        })
    }

    private func buffer(width: Int, height: Int) -> CVPixelBuffer? {
        let key = "\(width)x\(height)"
        if key != poolKey {
            let attributes: [CFString: Any] = [
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
            ]
            pool = nil
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
            poolKey = key
        }
        guard let pool else { return nil }
        var result: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &result)
        return result
    }

    /// Header, then the two planes packed row by row.
    private func pack(_ pixels: CVPixelBuffer, time: Double, turns: UInt32) -> Data {
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        var data = Data(capacity: Link.headerSize + width * height * 3 / 2)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        append(Link.frameMagic)
        append(UInt32(width))
        append(UInt32(height))
        append(turns)
        append(time)
        append(UInt64(0))
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        for plane in 0..<2 {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, plane) else { continue }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, plane)
            let rows = plane == 0 ? height : height / 2
            for row in 0..<rows {
                data.append(base.advanced(by: row * stride).assumingMemoryBound(to: UInt8.self), count: width)
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
        return data
    }
}
