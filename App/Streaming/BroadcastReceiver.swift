import CoreVideo
import Foundation
import Network
import QuartzCore
import ShahidCore

/// Receives the screen broadcast from the ShahidBroadcast extension over the phone's loopback connection,
/// and tells it which part of the screen to send.
final class BroadcastReceiver: @unchecked Sendable {
    /// Same values as in `Broadcast/SampleHandler.swift`.
    static let port: UInt16 = 47_321
    static let frameMagic: UInt32 = 0x5348_5846
    static let regionMagic: UInt32 = 0x5348_5852
    static let headerSize = 32

    private let feed: CaptureFeed
    private let queue = DispatchQueue(label: "shahid.broadcast.receiver")
    private let lock = NSLock()
    private var listener: NWListener?
    private var connection: NWConnection?
    private var lastRegion: Data?
    private var pools = PoolCache()
    /// Called on the receiver's queue when the extension connects or goes away.
    var onChange: (@Sendable (Bool) -> Void)?

    init(feed: CaptureFeed) {
        self.feed = feed
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard listener == nil, let port = NWEndpoint.Port(rawValue: Self.port) else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        parameters.allowLocalEndpointReuse = true
        guard let new = try? NWListener(using: parameters) else { return }
        new.newConnectionHandler = { [weak self] link in self?.adopt(link) }
        new.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.lock.withLock { self?.listener = nil }
                new.cancel()
            }
        }
        listener = new
        new.start(queue: queue)
    }

    private func adopt(_ link: NWConnection) {
        let (old, region) = lock.withLock { () -> (NWConnection?, Data?) in
            let old = connection
            connection = link
            return (old, lastRegion)
        }
        old?.cancel()
        link.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onChange?(true)
            case .failed, .cancelled:
                guard let self else { return }
                let current = self.lock.withLock { () -> Bool in
                    guard self.connection === link else { return false }
                    self.connection = nil
                    return true
                }
                if current { self.onChange?(false) }
            default:
                break
            }
        }
        link.start(queue: queue)
        if let region { link.send(content: region, completion: .idempotent) }
        readHeader(link)
    }

    private func readHeader(_ link: NWConnection) {
        link.receive(minimumIncompleteLength: Self.headerSize, maximumLength: Self.headerSize) {
            [weak self] data, _, complete, error in
            guard let self, let data, data.count == Self.headerSize, error == nil else {
                link.cancel()
                return
            }
            func word(_ index: Int) -> UInt32 {
                data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self) }
            }
            let time = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 16, as: Double.self) }
            let width = Int(word(1)), height = Int(word(2))
            guard word(0) == Self.frameMagic, width >= 2, height >= 2, width <= 4096, height <= 4096 else {
                link.cancel()
                return
            }
            if complete {
                link.cancel()
                return
            }
            self.readBody(link, width: width, height: height, turns: word(3), time: time)
        }
    }

    private func readBody(_ link: NWConnection, width: Int, height: Int, turns: UInt32, time: Double) {
        let size = width * height * 3 / 2
        link.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, _, error in
            guard let self, let data, data.count == size, error == nil else {
                link.cancel()
                return
            }
            if let pixels = self.unpack(data, width: width, height: height) {
                self.feed.accept(pixels, time: time, rotation: turns)
            }
            self.readHeader(link)
        }
    }

    private func unpack(_ data: Data, width: Int, height: Int) -> CVPixelBuffer? {
        guard let pool = pools.get(width: width, height: height,
                                   format: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange),
              let pixels = PixelBuffers.make(from: pool) else { return nil }
        CVPixelBufferLockBaseAddress(pixels, [])
        data.withUnsafeBytes { bytes in
            guard let source = bytes.baseAddress else { return }
            var offset = 0
            for plane in 0..<2 {
                guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, plane) else { continue }
                let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, plane)
                let rows = plane == 0 ? height : height / 2
                for row in 0..<rows {
                    memcpy(base.advanced(by: row * stride), source.advanced(by: offset), width)
                    offset += width
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return pixels
    }

    /// The wanted part of the screen, as fractions of the screen in both layouts.
    func send(_ region: CaptureFeed.Region) {
        func unit(_ rect: CGRect, _ size: CGSize) -> [Float32] {
            guard size.width > 0, size.height > 0 else { return [0, 0, 1, 1] }
            return [rect.minX / size.width, rect.minY / size.height, rect.width / size.width,
                    rect.height / size.height].map { Float32($0) }
        }
        let landscape: UInt32 = region.interfaceSize.width > region.interfaceSize.height ? 1 : 0
        let message = Self.message(turns: region.turns, landscape: landscape, stop: 0,
                                   numbers: unit(region.fixed, region.fixedSize)
                                       + unit(region.interface, region.interfaceSize))
        let link = lock.withLock { () -> NWConnection? in
            guard message != lastRegion else { return nil }
            lastRegion = message
            return connection
        }
        link?.send(content: message, completion: .idempotent)
    }

    /// Ends the broadcast.
    func sendStop() {
        let link = lock.withLock { () -> NWConnection? in
            lastRegion = nil
            return connection
        }
        link?.send(content: Self.message(turns: 0, landscape: 0, stop: 1, numbers: Array(repeating: 0, count: 8)),
                   completion: .idempotent)
    }

    private static func message(turns: UInt32, landscape: UInt32, stop: UInt32, numbers: [Float32]) -> Data {
        var data = Data()
        for word in [regionMagic, turns, landscape, stop] {
            withUnsafeBytes(of: word) { data.append(contentsOf: $0) }
        }
        for number in numbers {
            withUnsafeBytes(of: number) { data.append(contentsOf: $0) }
        }
        return data
    }
}
