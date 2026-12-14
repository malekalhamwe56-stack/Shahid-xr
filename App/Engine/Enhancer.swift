import CoreMedia
import CoreVideo
import Foundation
import ShahidCore
import VideoToolbox

/// The Neural Engine stages the user can switch on.
struct Enhancement: Equatable, Sendable {
    var upscale = false
    var smooth = false
    var denoise = false
    var denoiseStrength: Float = 0.5
    /// The slow, best upscaler. Only for saved videos.
    var bestUpscaler = false
    var stabilize = false
    var stabilizeStrength: Float = 0.6

    init(upscale: Bool = false, smooth: Bool = false, denoise: Bool = false, stabilize: Bool = false) {
        self.upscale = upscale
        self.smooth = smooth
        self.denoise = denoise
        self.stabilize = stabilize
    }

    var isActive: Bool { upscale || smooth || denoise || stabilize }
    static let stabilizerMargin: Float = 0.05
}

struct EnhancedFrame: @unchecked Sendable {
    var time: Double
    var buffer: CVPixelBuffer
    /// Stabiliser correction, in fractions of the stored frame.
    var shift = SIMD2<Float>()
}

enum EnhancerError: Error {
    case timeout
    case noBuffer
}

/// Format conversion on the media engine.
final class PixelConverter {
    private var session: VTPixelTransferSession?

    init() {
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
    }

    func convert(_ source: CVPixelBuffer, into pool: CVPixelBufferPool) -> CVPixelBuffer? {
        guard let session, let destination = PixelBuffers.make(from: pool),
              VTPixelTransferSessionTransferImage(session, from: source, to: destination) == noErr
        else { return nil }
        return destination
    }
}

/// Keeps one pool for a size and format that changes rarely.
struct PoolCache {
    private var pool: CVPixelBufferPool?
    private var key = ""

    mutating func get(width: Int, height: Int, format: OSType) -> CVPixelBufferPool? {
        let wanted = "\(width)x\(height)x\(format)"
        if wanted != key {
            pool = PixelBuffers.pool(width: width, height: height, format: format)
            key = wanted
        }
        return pool
    }
}

#if !targetEnvironment(simulator)
private final class ErrorBox: @unchecked Sendable {
    var error: (any Error)?
}

/// Shared plumbing of the three VideoToolbox processors.
private final class ProcessorSession {
    let processor = VTFrameProcessor()
    let source: CVPixelBufferPool
    let destination: CVPixelBufferPool
    let format: OSType

    init?(configuration: any VTFrameProcessorConfiguration, preferred: OSType) {
        let declared = configuration.sourcePixelBufferAttributes[kCVPixelBufferPixelFormatTypeKey as String]
        let listed = (declared as? [NSNumber]) ?? (declared as? NSNumber).map { [$0] } ?? []
        let supported = listed.map(\.uint32Value)
        let format = supported.contains(preferred) ? preferred : (supported.first ?? preferred)
        var sourceAttributes: [String: Any] = configuration.sourcePixelBufferAttributes
        var destinationAttributes: [String: Any] = configuration.destinationPixelBufferAttributes
        sourceAttributes[kCVPixelBufferPixelFormatTypeKey as String] = format
        destinationAttributes[kCVPixelBufferPixelFormatTypeKey as String] = format
        var source: CVPixelBufferPool?
        var destination: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, sourceAttributes as CFDictionary, &source)
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, destinationAttributes as CFDictionary, &destination)
        guard let source, let destination else { return nil }
        self.source = source
        self.destination = destination
        self.format = format
        do {
            try processor.startSession(configuration: configuration)
        } catch {
            return nil
        }
    }

    deinit { processor.endSession() }

    func run(_ parameters: any VTFrameProcessorParameters) throws {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ErrorBox()
        processor.process(parameters: parameters) { _, error in
            box.error = error
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 4) == .timedOut { throw EnhancerError.timeout }
        if let error = box.error { throw error }
    }

    static func frame(_ buffer: CVPixelBuffer, _ time: Double) throws -> VTFrameProcessorFrame {
        guard let frame = VTFrameProcessorFrame(
            buffer: buffer, presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 90_000))
        else { throw EnhancerError.noBuffer }
        return frame
    }
}
#endif

/// Runs the stages in order: noise, upscaling, then frame generation. Not thread safe.
final class FrameEnhancer {
    let options: Enhancement
    /// What is running and what could not run, for the diagnostics screen.
    private(set) var notes: [String: String] = [:]
    private let converter = PixelConverter()
    private var output = PoolCache()
    private var size = (0, 0)
    private var previous: (buffer: CVPixelBuffer, time: Double)?
    private var stabilizer = Stabilizer()
    private var motionPool = PoolCache()
    private var motionPrevious: CVPixelBuffer?
    private var shift = SIMD2<Float>()

    #if !targetEnvironment(simulator)
    private var denoiser: ProcessorSession?
    private var denoisePrevious = 0
    private var history: [(CVPixelBuffer, Double)] = []
    private var scaler: ProcessorSession?
    private var scale: Float = 1
    private var bestScaler: ProcessorSession?
    private var bestPrevious: (source: CVPixelBuffer, output: CVPixelBuffer, time: Double)?
    private var interpolator: ProcessorSession?
    #endif

    init(options: Enhancement) {
        self.options = options
    }

    /// Returns the frames to show for this input, oldest first.
    func process(_ buffer: CVPixelBuffer, time: Double, discontinuity: Bool) -> [EnhancedFrame] {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        if size != (width, height) {
            size = (width, height)
            prepare(width: width, height: height, format: CVPixelBufferGetPixelFormatType(buffer))
        }
        if discontinuity {
            previous = nil
            motionPrevious = nil
            stabilizer.reset()
            #if !targetEnvironment(simulator)
            history = []
            bestPrevious = nil
            #endif
        }
        var current = buffer
        var between: (CVPixelBuffer, Double)?
        let shiftBefore = shift
        if options.stabilize { steady(buffer) } else { shift = SIMD2() }
        #if !targetEnvironment(simulator)
        do { current = try denoise(current, time: time, discontinuity: discontinuity) } catch { drop("noise", error) }
        do { current = try upscale(current, time: time) } catch { drop("upscale", error) }
        do { between = try interpolate(current, time: time) } catch { drop("motion", error) }
        #endif
        previous = (current, time)

        var frames: [EnhancedFrame] = []
        if let between, let bgra = bgra(between.0) {
            frames.append(EnhancedFrame(time: between.1, buffer: bgra, shift: (shiftBefore + shift) / 2))
        }
        if let bgra = bgra(current) { frames.append(EnhancedFrame(time: time, buffer: bgra, shift: shift)) }
        return frames
    }

    /// Measures camera movement on a small copy and updates the correction.
    private func steady(_ buffer: CVPixelBuffer) {
        let width = 384
        let height = max(2, width * CVPixelBufferGetHeight(buffer) / max(CVPixelBufferGetWidth(buffer), 1)) & ~1
        guard let pool = motionPool.get(width: width, height: height, format: kCVPixelFormatType_32BGRA),
              let small = converter.convert(buffer, into: pool) else { return }
        defer { motionPrevious = small }
        guard let motionPrevious, let movement = FrameMotion.movement(from: motionPrevious, to: small) else {
            stabilizer.reset()
            shift = SIMD2()
            return
        }
        shift = stabilizer.step(movement: movement, strength: options.stabilizeStrength,
                                margin: Enhancement.stabilizerMargin)
        notes["stabilise"] = "on"
    }

    private func bgra(_ buffer: CVPixelBuffer) -> CVPixelBuffer? {
        guard let pool = output.get(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                                    format: kCVPixelFormatType_32BGRA) else { return nil }
        return converter.convert(buffer, into: pool)
    }

    private func drop(_ stage: String, _ error: any Error) {
        notes[stage] = "stopped: \(error.localizedDescription)"
        #if !targetEnvironment(simulator)
        if stage == "noise" { denoiser = nil }
        if stage == "upscale" { scaler = nil; bestScaler = nil }
        if stage == "motion" { interpolator = nil }
        #endif
    }

    private func prepare(width: Int, height: Int, format: OSType) {
        notes = [:]
        previous = nil
        #if targetEnvironment(simulator)
        if options.isActive { notes["ai"] = "needs a real iPhone" }
        #else
        history = []
        bestPrevious = nil
        denoiser = nil
        scaler = nil
        bestScaler = nil
        interpolator = nil
        scale = 1
        if options.denoise { prepareDenoise(width: width, height: height, format: format) }
        if options.upscale { prepareScaler(width: width, height: height, format: format) }
        if options.smooth {
            let outWidth = Int(Float(width) * scale), outHeight = Int(Float(height) * scale)
            prepareInterpolation(width: outWidth, height: outHeight, format: format)
        }
        #endif
    }

    #if !targetEnvironment(simulator)
    private func prepareDenoise(width: Int, height: Int, format: OSType) {
        guard VTTemporalNoiseFilterConfiguration.isSupported,
              let configuration = VTTemporalNoiseFilterConfiguration(
                frameWidth: width, frameHeight: height, sourcePixelFormat: format),
              let session = ProcessorSession(configuration: configuration, preferred: format)
        else {
            notes["noise"] = "not supported for \(width)×\(height)"
            return
        }
        denoisePrevious = max(configuration.previousFrameCount ?? 1, 1)
        denoiser = session
        notes["noise"] = "on"
    }

    private func prepareScaler(width: Int, height: Int, format: OSType) {
        if options.bestUpscaler, prepareBestScaler(width: width, height: height, format: format) { return }
        guard VTLowLatencySuperResolutionScalerConfiguration.isSupported else {
            notes["upscale"] = "not supported on this device"
            return
        }
        let factors = VTLowLatencySuperResolutionScalerConfiguration.supportedScaleFactors(
            frameWidth: width, frameHeight: height)
        let tooLarge = "\(width)×\(height) is already too large for live upscaling"
        guard let factor = factors.contains(2) ? 2 : factors.first else {
            notes["upscale"] = tooLarge
            return
        }
        let configuration = VTLowLatencySuperResolutionScalerConfiguration(
            frameWidth: width, frameHeight: height, scaleFactor: factor)
        guard let session = ProcessorSession(configuration: configuration, preferred: format) else {
            notes["upscale"] = tooLarge
            return
        }
        scaler = session
        scale = factor
        notes["upscale"] = "\(width)×\(height) → \(Int(Float(width) * factor))×\(Int(Float(height) * factor))"
    }

    private func prepareBestScaler(width: Int, height: Int, format: OSType) -> Bool {
        guard VTSuperResolutionScalerConfiguration.isSupported,
              let factor = VTSuperResolutionScalerConfiguration.supportedScaleFactors.first,
              let configuration = VTSuperResolutionScalerConfiguration(
                frameWidth: width, frameHeight: height, scaleFactor: factor, inputType: .video,
                usePrecomputedFlow: false, qualityPrioritization: .normal,
                revision: VTSuperResolutionScalerConfiguration.defaultRevision)
        else { return false }
        if configuration.configurationModelStatus != .ready {
            let semaphore = DispatchSemaphore(value: 0)
            configuration.downloadConfigurationModel { _ in semaphore.signal() }
            _ = semaphore.wait(timeout: .now() + 180)
        }
        guard configuration.configurationModelStatus == .ready,
              let session = ProcessorSession(configuration: configuration, preferred: format)
        else { return false }
        bestScaler = session
        scale = Float(factor)
        notes["upscale"] = "best quality ×\(factor)"
        return true
    }

    private func prepareInterpolation(width: Int, height: Int, format: OSType) {
        guard VTLowLatencyFrameInterpolationConfiguration.isSupported,
              let configuration = VTLowLatencyFrameInterpolationConfiguration(
                frameWidth: width, frameHeight: height, numberOfInterpolatedFrames: 1),
              let session = ProcessorSession(configuration: configuration, preferred: format)
        else {
            notes["motion"] = "not supported for \(width)×\(height)"
            return
        }
        interpolator = session
        notes["motion"] = "on"
    }

    private func copy(_ buffer: CVPixelBuffer, into pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        guard let copy = converter.convert(buffer, into: pool) else { throw EnhancerError.noBuffer }
        return copy
    }

    private func make(_ pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        guard let buffer = PixelBuffers.make(from: pool) else { throw EnhancerError.noBuffer }
        return buffer
    }

    private func denoise(_ buffer: CVPixelBuffer, time: Double, discontinuity: Bool) throws -> CVPixelBuffer {
        guard let denoiser else { return buffer }
        let source = try copy(buffer, into: denoiser.source)
        defer {
            history.append((source, time))
            if history.count > denoisePrevious { history.removeFirst() }
        }
        guard !history.isEmpty else { return buffer }
        let result = try make(denoiser.destination)
        let previousFrames = try history.reversed().map { try ProcessorSession.frame($0.0, $0.1) }
        guard let parameters = VTTemporalNoiseFilterParameters(
            sourceFrame: try ProcessorSession.frame(source, time), nextFrames: [], previousFrames: previousFrames,
            destinationFrame: try ProcessorSession.frame(result, time), filterStrength: options.denoiseStrength,
            hasDiscontinuity: discontinuity)
        else { throw EnhancerError.noBuffer }
        try denoiser.run(parameters)
        return result
    }

    private func upscale(_ buffer: CVPixelBuffer, time: Double) throws -> CVPixelBuffer {
        if let bestScaler {
            let source = try copy(buffer, into: bestScaler.source)
            let result = try make(bestScaler.destination)
            let previousSource = try bestPrevious.map { try ProcessorSession.frame($0.source, $0.time) }
            let previousOutput = try bestPrevious.map { try ProcessorSession.frame($0.output, $0.time) }
            guard let parameters = VTSuperResolutionScalerParameters(
                sourceFrame: try ProcessorSession.frame(source, time), previousFrame: previousSource,
                previousOutputFrame: previousOutput, opticalFlow: nil, submissionMode: .sequential,
                destinationFrame: try ProcessorSession.frame(result, time))
            else { throw EnhancerError.noBuffer }
            try bestScaler.run(parameters)
            bestPrevious = (source, result, time)
            return result
        }
        guard let scaler else { return buffer }
        let source = try copy(buffer, into: scaler.source)
        let result = try make(scaler.destination)
        let parameters = VTLowLatencySuperResolutionScalerParameters(
            sourceFrame: try ProcessorSession.frame(source, time),
            destinationFrame: try ProcessorSession.frame(result, time))
        try scaler.run(parameters)
        return result
    }

    private func interpolate(_ buffer: CVPixelBuffer, time: Double) throws -> (CVPixelBuffer, Double)? {
        guard let interpolator, let previous, time > previous.time, time - previous.time < 0.2,
              CVPixelBufferGetWidth(previous.buffer) == CVPixelBufferGetWidth(buffer)
        else { return nil }
        let source = try copy(buffer, into: interpolator.source)
        let before = try copy(previous.buffer, into: interpolator.source)
        let result = try make(interpolator.destination)
        let middle = (previous.time + time) / 2
        guard let parameters = VTLowLatencyFrameInterpolationParameters(
            sourceFrame: try ProcessorSession.frame(source, time),
            previousFrame: try ProcessorSession.frame(before, previous.time),
            interpolationPhase: [0.5],
            destinationFrames: [try ProcessorSession.frame(result, middle)])
        else { throw EnhancerError.noBuffer }
        try interpolator.run(parameters)
        return (result, middle)
    }
    #endif
}

/// Feeds the enhancer from playback without ever blocking the display.
final class LivePipeline: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.malekalhamwe.shahidxr.enhance", qos: .userInteractive)
    private let lock = NSLock()
    private let enhancer: FrameEnhancer   // used on `queue` only
    private var ready: [EnhancedFrame] = []
    private var busy = false
    private var generation = 0
    private var lastSubmitted = -1.0
    private var notes: [String: String] = [:]
    private var skipped = 0
    private var milliseconds = 0.0

    let options: Enhancement

    init(options: Enhancement) {
        self.options = options
        enhancer = FrameEnhancer(options: options)
    }

    func submit(_ buffer: CVPixelBuffer, time: Double) {
        lock.lock()
        if busy {
            skipped += 1
            lock.unlock()
            return
        }
        busy = true
        let jumped = time < lastSubmitted || time - lastSubmitted > 0.5
        if jumped {
            ready = []
            generation += 1
        }
        lastSubmitted = time
        let current = generation
        lock.unlock()

        let input = Transfer(buffer)
        queue.async { [self] in
            let start = DispatchTime.now().uptimeNanoseconds
            let frames = enhancer.process(input.value, time: time, discontinuity: jumped)
            let spent = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            lock.lock()
            if current == generation {
                ready.append(contentsOf: frames)
                if ready.count > 8 { ready.removeFirst(ready.count - 8) }
            }
            notes = enhancer.notes
            milliseconds = milliseconds == 0 ? spent : milliseconds * 0.9 + spent * 0.1
            busy = false
            lock.unlock()
        }
    }

    /// The newest frame that is due, removing older ones.
    func frame(at time: Double) -> EnhancedFrame? {
        lock.lock()
        defer { lock.unlock() }
        guard let index = ready.lastIndex(where: { $0.time <= time + 0.02 }) else { return nil }
        let frame = ready[index]
        ready.removeFirst(index + 1)
        return frame
    }

    var report: String {
        lock.lock()
        defer { lock.unlock() }
        let stages = notes.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        return "\(stages)\nAI time per frame: \(String(format: "%.1f", milliseconds)) ms, skipped: \(skipped)"
    }
}
