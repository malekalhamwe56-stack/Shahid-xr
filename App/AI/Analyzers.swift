import Accelerate
import CoreML
import CoreVideo
import Metal
import ShahidCore
import Vision

struct SceneReport: Sendable, Equatable {
    var stats = ImageStats()
    var tags: Set<SceneTag> = []
    /// Face boxes as x, y, width, height from the top left.
    var faces: [SIMD4<Float>] = []
    var labels: [String] = []
}

/// Looks at a small copy of the picture with Vision. Use from one queue.
final class SceneWorker {
    private var previousLuma: [Float] = []

    func analyze(_ buffer: CVPixelBuffer) -> SceneReport {
        var report = SceneReport()
        report.stats = stats(buffer)
        let classify = VNClassifyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer)
        // The classifier needs the Neural Engine, which the simulator does not have.
        try? handler.perform([classify])
        try? handler.perform([faces])
        let labels = (classify.results ?? []).filter { $0.confidence > 0.2 }
            .prefix(12).map { ($0.identifier, $0.confidence) }
        report.faces = (faces.results ?? []).prefix(4).map { face in
            let box = face.boundingBox
            return SIMD4(Float(box.minX), Float(1 - box.maxY), Float(box.width), Float(box.height))
        }
        report.tags = SceneClassifier.tags(stats: report.stats, labels: labels, faces: report.faces.count)
        report.labels = labels.map(\.0)
        return report
    }

    private func stats(_ buffer: CVPixelBuffer) -> ImageStats {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else {
            return ImageStats()
        }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let columns = 64, rows = 36
        var sample = [UInt8](repeating: 0, count: columns * rows * 4)
        for y in 0..<rows {
            for x in 0..<columns {
                let source = (y * height / rows) * row + (x * width / columns) * 4
                for channel in 0..<4 { sample[(y * columns + x) * 4 + channel] = base[source + channel] }
            }
        }
        return ImageStats.measure(bgra: sample, width: columns, height: rows, previousLuma: &previousLuma)
    }
}

/// Estimates how far away each pixel is with Depth Anything V2 (Core ML). Use from one queue.
final class DepthWorker {
    static let resource = "DepthAnythingV2SmallF16"
    static var isBundled: Bool { Bundle.main.url(forResource: resource, withExtension: "mlmodelc") != nil }

    let width: Int
    let height: Int
    private let model: MLModel
    private let input: String
    private let output: String
    private let device: any MTLDevice
    private var textures: [any MTLTexture] = []
    private var index = 0
    private var smoothed: [Float] = []
    private var range: (low: Float, high: Float)?

    init?(device: any MTLDevice) {
        guard let url = Bundle.main.url(forResource: Self.resource, withExtension: "mlmodelc") else { return nil }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        guard let model = try? MLModel(contentsOf: url, configuration: configuration) else { return nil }
        let inputs = model.modelDescription.inputDescriptionsByName
        guard let image = inputs.first(where: { $0.value.type == .image }),
              let constraint = image.value.imageConstraint,
              let output = model.modelDescription.outputDescriptionsByName.keys.first
        else { return nil }
        self.model = model
        self.input = image.key
        self.output = output
        width = constraint.pixelsWide
        height = constraint.pixelsHigh
        self.device = device
    }

    /// `buffer` is BGRA at the model's size. Returns a grey texture, white meaning near.
    func estimate(_ buffer: CVPixelBuffer) -> (any MTLTexture)? {
        guard let features = try? MLDictionaryFeatureProvider(
                dictionary: [input: MLFeatureValue(pixelBuffer: buffer)]),
              let result = try? model.prediction(from: features),
              let value = result.featureValue(for: output),
              let (values, w, h) = read(value)
        else { return nil }

        var low: Float = 0, high: Float = 0
        vDSP_minv(values, 1, &low, vDSP_Length(values.count))
        vDSP_maxv(values, 1, &high, vDSP_Length(values.count))
        if let range {
            low = range.low * 0.8 + low * 0.2
            high = range.high * 0.8 + high * 0.2
        }
        range = (low, high)
        let span = max(high - low, 0.0001)

        // Blend with the previous estimate, so depth does not flicker.
        if smoothed.count != values.count { smoothed = values.map { ($0 - low) / span } }
        for i in values.indices {
            let now = min(max((values[i] - low) / span, 0), 1)
            let change = abs(now - smoothed[i])
            smoothed[i] += (now - smoothed[i]) * (change > 0.25 ? 1 : 0.5)
        }
        let bytes = smoothed.map { UInt8(min(max($0, 0), 1) * 255) }

        if textures.first?.width != w || textures.first?.height != h {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h,
                                                                      mipmapped: false)
            textures = (0..<3).compactMap { _ in device.makeTexture(descriptor: descriptor) }
        }
        guard textures.count == 3 else { return nil }
        index = (index + 1) % 3
        textures[index].replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w)
        return textures[index]
    }

    private func read(_ value: MLFeatureValue) -> ([Float], Int, Int)? {
        if let buffer = value.imageBufferValue {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
            let row = CVPixelBufferGetBytesPerRow(buffer)
            var values = [Float](repeating: 0, count: w * h)
            switch CVPixelBufferGetPixelFormatType(buffer) {
            case kCVPixelFormatType_OneComponent16Half:
                values.withUnsafeMutableBytes { target in
                    var source = vImage_Buffer(data: base, height: vImagePixelCount(h), width: vImagePixelCount(w),
                                               rowBytes: row)
                    var destination = vImage_Buffer(data: target.baseAddress, height: vImagePixelCount(h),
                                                    width: vImagePixelCount(w), rowBytes: w * 4)
                    vImageConvert_Planar16FtoPlanarF(&source, &destination, 0)
                }
            case kCVPixelFormatType_OneComponent8:
                let bytes = base.assumingMemoryBound(to: UInt8.self)
                for y in 0..<h {
                    for x in 0..<w { values[y * w + x] = Float(bytes[y * row + x]) }
                }
            case kCVPixelFormatType_OneComponent32Float:
                for y in 0..<h {
                    let line = base.advanced(by: y * row).assumingMemoryBound(to: Float.self)
                    for x in 0..<w { values[y * w + x] = line[x] }
                }
            default:
                return nil
            }
            return (values, w, h)
        }
        if let array = value.multiArrayValue, array.shape.count >= 2 {
            let h = array.shape[array.shape.count - 2].intValue, w = array.shape[array.shape.count - 1].intValue
            guard array.count == w * h else { return nil }
            return ((0..<array.count).map { array[$0].floatValue }, w, h)
        }
        return nil
    }
}
