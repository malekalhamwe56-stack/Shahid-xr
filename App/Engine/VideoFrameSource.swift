import AVFoundation
import CoreVideo
import Metal
import QuartzCore

/// Latest frame of the current video as a Metal texture. One instance serves every output.
@MainActor
final class VideoFrameSource {
    struct Frame {
        let texture: any MTLTexture
        /// Changes whenever the picture changes.
        let serial: Int
        let time: Double
        let shift: SIMD2<Float>
    }

    private var output: AVPlayerItemVideoOutput?
    private weak var item: AVPlayerItem?
    private var cache: CVMetalTextureCache?
    private var current: BufferTexture?
    private var serial = 0
    private var time = 0.0
    private var shift = SIMD2<Float>()
    private var pipeline: LivePipeline?

    private(set) var enhancement = Enhancement()

    var report: String { pipeline?.report ?? "AI stages off" }
    /// The picture now on screen, for snapshots.
    var pixelBuffer: CVPixelBuffer? { current?.buffer }

    func attach(to item: AVPlayerItem) {
        current = nil
        self.item = item
        addOutput()
    }

    func setEnhancement(_ new: Enhancement) {
        guard new != enhancement else { return }
        let formatChanges = new.isActive != enhancement.isActive
        enhancement = new
        pipeline = new.isActive ? LivePipeline(options: new) : nil
        if formatChanges, item != nil { addOutput() }
    }

    private func addOutput() {
        guard let item else { return }
        if let output { item.remove(output) }
        // Ask for Rec. 709, so iOS converts HDR and other colour spaces to SDR first.
        let format = enhancement.isActive
            ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            : kCVPixelFormatType_32BGRA
        let settings: [String: any Sendable] = [
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            kCVPixelBufferPixelFormatTypeKey as String: format,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVPlayerItemVideoOutput(outputSettings: settings)
        item.add(output)
        self.output = output
    }

    func frame(playing: Bool) -> Frame? {
        guard let output else { return nil }
        let now = output.itemTime(forHostTime: CACurrentMediaTime())
        if let pipeline {
            // Ask ahead of time, so the Neural Engine finishes before the frame is due.
            let ahead = playing ? CMTimeAdd(now, CMTime(seconds: 0.12, preferredTimescale: 600)) : now
            if output.hasNewPixelBuffer(forItemTime: ahead) {
                var display = CMTime.zero
                if let pixels = output.copyPixelBuffer(forItemTime: ahead, itemTimeForDisplay: &display) {
                    pipeline.submit(pixels, time: display.seconds)
                }
            }
            if let frame = pipeline.frame(at: now.seconds) {
                shift = frame.shift
                show(frame.buffer, time: frame.time)
            }
        } else if output.hasNewPixelBuffer(forItemTime: now),
                  let pixels = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) {
            shift = SIMD2()
            show(pixels, time: now.seconds)
        }
        return current.map { Frame(texture: $0.texture, serial: serial, time: time, shift: shift) }
    }

    private func show(_ buffer: CVPixelBuffer, time: Double) {
        if cache == nil { cache = MetalCore.shared?.makeTextureCache() }
        guard let cache, let wrapped = BufferTexture(buffer, cache: cache) else { return }
        current = wrapped
        serial += 1
        self.time = time
    }

    func close() {
        current = nil
        item = nil
        output = nil
        flushCache()
    }

    func flushCache() {
        if let cache { CVMetalTextureCacheFlush(cache, 0) }
    }
}
