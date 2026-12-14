import AVFoundation
import CoreVideo
import Metal
import QuartzCore

/// Latest decoded frame of the current video as a Metal texture, without copying pixels.
/// One instance serves both the glasses and the phone preview.
@MainActor
final class VideoFrameSource {
    private var output: AVPlayerItemVideoOutput?
    private var cache: CVMetalTextureCache?
    private var holder: CVMetalTexture?

    func attach(to item: AVPlayerItem) {
        // Ask for Rec. 709 BGRA, so iOS converts HDR and other colour spaces to SDR first.
        let settings: [String: any Sendable] = [
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVPlayerItemVideoOutput(outputSettings: settings)
        item.add(output)
        self.output = output
        holder = nil
    }

    func texture() -> (any MTLTexture)? {
        guard let output, let core = MetalCore.shared else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: time),
           let pixels = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            if cache == nil {
                CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, core.device, nil, &cache)
            }
            if let cache {
                var wrapped: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(
                    kCFAllocatorDefault, cache, pixels, nil, MetalCore.pixelFormat,
                    CVPixelBufferGetWidth(pixels), CVPixelBufferGetHeight(pixels), 0, &wrapped)
                if let wrapped { holder = wrapped }
            }
        }
        return holder.flatMap { CVMetalTextureGetTexture($0) }
    }

    func flushCache() {
        if let cache { CVMetalTextureCacheFlush(cache, 0) }
    }
}
