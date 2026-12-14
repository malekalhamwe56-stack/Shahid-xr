@preconcurrency import AVFoundation
import CoreVideo
import Metal
import ShahidCore

enum ExportError: Error {
    case noVideo
    case gpu
    case writer(String)
}

/// Renders one video with the chosen processing into a new file, entirely on the phone.
enum Exporter {
    struct Plan: Sendable {
        var source: URL
        var output: URL
        var options: Job.Options
        var settings: ColorSettings
        var lut: CubeLUT?
    }

    private final class Cancel: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false

        func set() {
            lock.lock()
            value = true
            lock.unlock()
        }

        var isSet: Bool {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    static func run(_ plan: Plan, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: plan.source)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideo }
        let size = try await video.load(.naturalSize)
        let transform = try await video.load(.preferredTransform)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        var audioFormat: CMFormatDescription?
        if let audio { audioFormat = try await audio.load(.formatDescriptions).first }
        let source = Source(asset: Transfer(asset), video: Transfer(video), audio: Transfer(audio),
                            audioFormat: Transfer(audioFormat), size: size,
                            turns: ScreenLayout.quarterTurns(a: transform.a, b: transform.b), duration: duration)
        let cancel = Cancel()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                // A thread of its own: this blocks while frames are processed.
                DispatchQueue(label: "com.malekalhamwe.shahidxr.export", qos: .userInitiated).async {
                    do {
                        try render(plan, source, cancel: cancel, progress: progress)
                        done.resume()
                    } catch {
                        try? FileManager.default.removeItem(at: plan.output)
                        done.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancel.set()
        }
    }

    private struct Source: Sendable {
        var asset: Transfer<AVURLAsset>
        var video: Transfer<AVAssetTrack>
        var audio: Transfer<AVAssetTrack?>
        var audioFormat: Transfer<CMFormatDescription?>
        var size: CGSize
        var turns: UInt32
        var duration: Double
    }

    private static func reader(_ source: Source, format: OSType) throws -> (AVAssetReader, AVAssetReaderTrackOutput) {
        let reader = try AVAssetReader(asset: source.asset.value)
        let output = AVAssetReaderTrackOutput(track: source.video.value, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: format,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        return (reader, output)
    }

    /// First pass of stabilisation: how the camera moved in every frame.
    private static func corrections(_ source: Source, cancel: Cancel,
                                    progress: @Sendable (Double) -> Void) throws -> [SIMD2<Float>] {
        let (reader, output) = try reader(source, format: kCVPixelFormatType_32BGRA)
        guard reader.startReading() else { throw ExportError.noVideo }
        let converter = PixelConverter()
        var pool = PoolCache()
        var previous: CVPixelBuffer?
        var movements: [SIMD2<Float>] = []
        while let sample = output.copyNextSampleBuffer() {
            if cancel.isSet { throw CancellationError() }
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let width = 384
            let height = max(2, width * CVPixelBufferGetHeight(pixels) / max(CVPixelBufferGetWidth(pixels), 1)) & ~1
            var movement = SIMD2<Float>()
            if let small = pool.get(width: width, height: height, format: kCVPixelFormatType_32BGRA)
                .flatMap({ converter.convert(pixels, into: $0) }) {
                if let previous { movement = FrameMotion.movement(from: previous, to: small) ?? SIMD2() }
                previous = small
            }
            movements.append(movement)
            if source.duration > 0 {
                progress(min(CMSampleBufferGetPresentationTimeStamp(sample).seconds / source.duration, 1))
            }
        }
        return Stabilizer.corrections(movements: movements, radius: 30, margin: Enhancement.stabilizerMargin)
    }

    private static func render(_ plan: Plan, _ source: Source, cancel: Cancel,
                               progress: @escaping @Sendable (Double) -> Void) throws {
        guard let core = MetalCore.shared, let cache = core.makeTextureCache() else { throw ExportError.gpu }
        let shifts = plan.options.stabilize
            ? try corrections(source, cancel: cancel) { progress($0 * 0.25) }
            : []
        let base = plan.options.stabilize ? 0.25 : 0

        var enhancement = Enhancement()
        enhancement.upscale = plan.options.upscale
        enhancement.smooth = plan.options.interpolate
        enhancement.denoise = plan.options.denoise
        enhancement.bestUpscaler = true
        let enhancer = FrameEnhancer(options: enhancement)
        let processor = PictureProcessor(core: core)

        let (reader, videoOutput) = try reader(
            source, format: enhancement.isActive ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                                                 : kCVPixelFormatType_32BGRA)
        var audioOutput: AVAssetReaderTrackOutput?
        var audioReader: AVAssetReader?
        if let track = source.audio.value {
            // A second reader, so sound and picture can be pulled at their own pace.
            let reader = try AVAssetReader(asset: source.asset.value)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(output)
            if reader.startReading() {
                audioReader = reader
                audioOutput = output
            }
        }
        guard reader.startReading() else { throw ExportError.noVideo }
        defer {
            reader.cancelReading()
            audioReader?.cancelReading()
        }

        try? FileManager.default.removeItem(at: plan.output)
        let writer = try AVAssetWriter(outputURL: plan.output, fileType: .mp4)
        var videoInput: AVAssetWriterInput?
        var adaptor: AVAssetWriterInputPixelBufferAdaptor?
        var audioInput: AVAssetWriterInput?
        if audioOutput != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil,
                                           sourceFormatHint: source.audioFormat.value)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        var audioDone = audioInput == nil
        func pumpAudio(until time: CMTime?) {
            guard let audioInput, let audioOutput, !audioDone else { return }
            while audioInput.isReadyForMoreMediaData {
                guard let sample = audioOutput.copyNextSampleBuffer() else {
                    audioInput.markAsFinished()
                    audioDone = true
                    return
                }
                audioInput.append(sample)
                if let time, CMSampleBufferGetPresentationTimeStamp(sample) > time { return }
            }
        }

        var frameIndex = 0
        var lastTime = -1.0

        func write(_ frame: EnhancedFrame, shift: SIMD2<Float>) throws {
            guard let input = BufferTexture(frame.buffer, cache: cache),
                  let commands = core.queue.makeCommandBuffer() else { throw ExportError.gpu }
            var request = PictureProcessor.Request()
            request.settings = plan.options.picture ? plan.settings : .neutral
            request.lut = plan.options.picture ? plan.lut : nil
            request.rotation = source.turns
            request.maximumPixels = 3840 * 2160
            request.seed = Float(frameIndex % 997) / 997
            guard let picture = processor.encode(commands, source: input.texture, request) else {
                throw ExportError.gpu
            }

            if videoInput == nil {
                let width = picture.width, height = picture.height
                let settings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.hevc,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoColorPropertiesKey: [
                        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                    ]
                ]
                let new = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
                new.expectsMediaDataInRealTime = false
                adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: new, sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                    kCVPixelBufferMetalCompatibilityKey as String: true
                ])
                guard writer.canAdd(new) else { throw ExportError.writer("video format") }
                writer.add(new)
                videoInput = new
                guard writer.startWriting() else {
                    throw ExportError.writer(writer.error?.localizedDescription ?? "start")
                }
                writer.startSession(atSourceTime: .zero)
            }
            guard let videoInput, let adaptor, let pool = adaptor.pixelBufferPool,
                  let pixels = PixelBuffers.make(from: pool),
                  let target = BufferTexture(pixels, cache: cache) else { throw ExportError.gpu }

            // Draw the processed frame, with the stabiliser shift, into the writer's buffer.
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { throw ExportError.gpu }
            // A single picture, even for very wide videos.
            let margin: Float = plan.options.stabilize ? Enhancement.stabilizerMargin : 0
            var uniforms = StageUniforms()
            uniforms.areaSize = SIMD2(Float(picture.width), Float(picture.height))
            uniforms.destSize = uniforms.areaSize
            uniforms.uvOrigin = SIMD2(repeating: margin) - shift
            uniforms.uvSize = SIMD2(repeating: 1 - 2 * margin)
            encoder.setRenderPipelineState(core.compose)
            encoder.setFragmentTexture(picture.texture, index: 0)
            encoder.setFragmentTexture(picture.blurred, index: 1)
            encoder.setFragmentTexture(core.blank, index: 2)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<StageUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            if let error = commands.error { throw error }

            let time = CMTime(seconds: frame.time, preferredTimescale: 90_000)
            while !videoInput.isReadyForMoreMediaData {
                if cancel.isSet { throw CancellationError() }
                pumpAudio(until: time)
                if writer.status == .failed { throw ExportError.writer(writer.error?.localizedDescription ?? "") }
                Thread.sleep(forTimeInterval: 0.005)
            }
            guard adaptor.append(pixels, withPresentationTime: time) else {
                throw ExportError.writer(writer.error?.localizedDescription ?? "append")
            }
            pumpAudio(until: time)
            frameIndex += 1
        }

        var index = 0
        while let sample = videoOutput.copyNextSampleBuffer() {
            if cancel.isSet { throw CancellationError() }
            // Stop for a while when the phone is very hot.
            while ProcessInfo.processInfo.thermalState == .critical {
                if cancel.isSet { throw CancellationError() }
                Thread.sleep(forTimeInterval: 2)
            }
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let shift = index < shifts.count ? shifts[index] : SIMD2()
            index += 1
            try autoreleasepool {
                let frames: [EnhancedFrame] = enhancement.isActive
                    ? enhancer.process(pixels, time: time, discontinuity: false)
                    : [EnhancedFrame(time: time, buffer: pixels)]
                for frame in frames where frame.time > lastTime {
                    try write(frame, shift: Self.upright(shift, turns: source.turns))
                    lastTime = frame.time
                }
            }
            if source.duration > 0 { progress(base + (1 - base) * min(time / source.duration, 1)) }
        }
        if reader.status == .failed { throw reader.error ?? ExportError.noVideo }
        guard let videoInput else { throw ExportError.noVideo }
        videoInput.markAsFinished()
        while !audioDone {
            if cancel.isSet { throw CancellationError() }
            pumpAudio(until: nil)
            if writer.status == .failed { break }
            Thread.sleep(forTimeInterval: 0.005)
        }
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        guard writer.status == .completed else {
            throw ExportError.writer(writer.error?.localizedDescription ?? "finish")
        }
        progress(1)
    }

    private static func upright(_ shift: SIMD2<Float>, turns: UInt32) -> SIMD2<Float> {
        switch turns {
        case 1: SIMD2(-shift.y, shift.x)
        case 2: SIMD2(-shift.x, -shift.y)
        case 3: SIMD2(shift.y, -shift.x)
        default: shift
        }
    }
}
