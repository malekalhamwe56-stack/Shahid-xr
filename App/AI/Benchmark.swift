import CoreVideo
import Metal
import ShahidCore

/// Times each processing stage on this phone with a generated picture.
enum Benchmark {
    struct Result: Identifiable, Sendable {
        let id = UUID()
        var name: String
        var value: String
    }

    private static func picture(width: Int, height: Int, format: OSType, shift: Int) -> CVPixelBuffer? {
        guard let pool = PixelBuffers.pool(width: width, height: height, format: kCVPixelFormatType_32BGRA),
              let buffer = PixelBuffers.make(from: pool) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) {
            let row = CVPixelBufferGetBytesPerRow(buffer)
            for y in 0..<height {
                for x in 0..<width {
                    let value = UInt8(truncatingIfNeeded: ((x + shift) / 8 ^ y / 8) * 17 + (x * y) % 13)
                    base[y * row + x * 4] = value
                    base[y * row + x * 4 + 1] = value
                    base[y * row + x * 4 + 2] = UInt8(truncatingIfNeeded: x / 4)
                    base[y * row + x * 4 + 3] = 255
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard format != kCVPixelFormatType_32BGRA else { return buffer }
        guard let target = PixelBuffers.pool(width: width, height: height, format: format) else { return nil }
        return PixelConverter().convert(buffer, into: target)
    }

    private static func milliseconds(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    private static func stage(_ name: String, _ options: Enhancement) -> Result {
        let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let frames = (0..<6).compactMap { picture(width: 960, height: 540, format: format, shift: $0 * 3) }
        guard frames.count == 6 else { return Result(name: name, value: "no test picture") }
        let enhancer = FrameEnhancer(options: options)
        var times: [Double] = []
        for (index, frame) in frames.enumerated() {
            times.append(milliseconds {
                _ = enhancer.process(frame, time: Double(index) / 30, discontinuity: false)
            })
        }
        let note = enhancer.notes.values.first ?? ""
        let average = times.dropFirst(2).reduce(0, +) / Double(max(times.count - 2, 1))
        return Result(name: name, value: String(format: "%.1f ms · %@", average, note))
    }

    /// Runs away from the main thread.
    static func run() -> [Result] {
        var results: [Result] = []
        results.append(stage("Upscale 960×540", Enhancement(upscale: true)))
        results.append(stage("New frames 960×540", Enhancement(smooth: true)))
        results.append(stage("Temporal noise 960×540", Enhancement(denoise: true)))
        results.append(stage("Stabiliser", Enhancement(stabilize: true)))

        if let core = MetalCore.shared, let cache = core.makeTextureCache(),
           let pixels = picture(width: 1920, height: 1080, format: kCVPixelFormatType_32BGRA, shift: 0),
           let input = BufferTexture(pixels, cache: cache) {
            let processor = PictureProcessor(core: core)
            var request = PictureProcessor.Request()
            request.settings.sharpen = 0.5
            request.settings.denoise = 0.5
            request.settings.deband = 0.5
            request.settings.localContrast = 0.4
            request.settings.contrast = 0.1
            var total = 0.0, count = 0
            for _ in 0..<20 {
                guard let commands = core.queue.makeCommandBuffer() else { break }
                processor.encode(commands, source: input.texture, request)
                commands.commit()
                commands.waitUntilCompleted()
                total += (commands.gpuEndTime - commands.gpuStartTime) * 1000
                count += 1
            }
            if count > 0 {
                results.append(Result(name: "Picture pass 1080p, heavy (GPU)",
                                      value: String(format: "%.2f ms", total / Double(count))))
            }
            let worker = SceneWorker()
            if let small = picture(width: 384, height: 216, format: kCVPixelFormatType_32BGRA, shift: 0) {
                _ = worker.analyze(small)
                let time = milliseconds { _ = worker.analyze(small) }
                results.append(Result(name: "Scene analysis", value: String(format: "%.1f ms", time)))
            }
            if let depth = DepthWorker(device: core.device),
               let image = picture(width: depth.width, height: depth.height, format: kCVPixelFormatType_32BGRA,
                                   shift: 0) {
                _ = depth.estimate(image)
                let time = milliseconds { _ = depth.estimate(image) }
                results.append(Result(name: "Depth (Depth Anything V2)", value: String(format: "%.1f ms", time)))
            } else {
                results.append(Result(name: "Depth (Depth Anything V2)", value: "model not bundled"))
            }
        }
        results.append(Result(name: "Apple Intelligence model", value: LocalModel.isAvailable ? "available" : "not available"))
        return results
    }
}
