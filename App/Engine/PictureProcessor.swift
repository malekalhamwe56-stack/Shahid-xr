import Metal
import ShahidCore

/// Turns one decoded frame into the processed, upright picture. Each user owns its own instance.
final class PictureProcessor {
    struct Output {
        let texture: any MTLTexture
        /// Small copy for local contrast, room lighting and the glow around the picture.
        let blurred: any MTLTexture
        var width: Int { texture.width }
        var height: Int { texture.height }
    }

    struct Request {
        var settings = ColorSettings()
        var compare: CompareMode = .enhanced
        var rotation: UInt32 = 0
        var faces: [SIMD4<Float>] = []
        var seed: Float = 0
        var lut: CubeLUT?
        var maximumPixels = 2560 * 1440
    }

    private let core: MetalCore
    private var target: (any MTLTexture)?
    private var small: (any MTLTexture)?
    private var table: (any MTLTexture)?
    private var tableKey: ColorSettings?
    private var tableName = ""

    private(set) var output: Output?

    init(core: MetalCore) {
        self.core = core
    }

    static func size(sourceWidth: Int, sourceHeight: Int, rotation: UInt32, maximumPixels: Int) -> (Int, Int) {
        let turned = rotation == 1 || rotation == 3
        var width = Double(turned ? sourceHeight : sourceWidth)
        var height = Double(turned ? sourceWidth : sourceHeight)
        let scale = (Double(maximumPixels) / max(width * height, 1)).squareRoot()
        if scale < 1 {
            width *= scale
            height *= scale
        }
        return (max(Int(width) & ~1, 2), max(Int(height) & ~1, 2))
    }

    private func grade(_ request: Request) -> Bool {
        let key = request.settings.gradeKey
        guard request.lut != nil || key != ColorSettings.neutral.gradeKey else { return false }
        if key != tableKey || tableName != request.settings.lutName || table == nil {
            table = makeTable(request.settings, lut: request.lut)
            tableKey = key
            tableName = request.settings.lutName
        }
        return table != nil
    }

    private func makeTable(_ settings: ColorSettings, lut: CubeLUT?) -> (any MTLTexture)? {
        let n = ColorGrade.tableSize
        let values = ColorGrade.table(for: settings, imported: lut)
        var packed = [UInt32](repeating: 0, count: n * n * n)
        for i in 0..<packed.count {
            let r = UInt32(values[i * 4] * 1023 + 0.5)
            let g = UInt32(values[i * 4 + 1] * 1023 + 0.5)
            let b = UInt32(values[i * 4 + 2] * 1023 + 0.5)
            packed[i] = r | g << 10 | b << 20 | 3 << 30
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgb10a2Unorm
        descriptor.width = n
        descriptor.height = n
        descriptor.depth = n
        descriptor.usage = .shaderRead
        guard let texture = core.device.makeTexture(descriptor: descriptor) else { return nil }
        packed.withUnsafeBytes {
            texture.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: n * 4, bytesPerImage: n * n * 4)
        }
        return texture
    }

    @discardableResult
    func encode(_ buffer: any MTLCommandBuffer, source: any MTLTexture, _ request: Request) -> Output? {
        let (width, height) = Self.size(sourceWidth: source.width, sourceHeight: source.height,
                                        rotation: request.rotation, maximumPixels: request.maximumPixels)
        if target?.width != width || target?.height != height {
            target = core.makeTarget(width: width, height: height, format: MetalCore.workingFormat)
            small = core.makeTarget(width: width / 8, height: height / 8, format: MetalCore.pixelFormat)
        }
        guard let target, let small else { return nil }

        let useLUT = grade(request)
        var uniforms = PictureUniforms(settings: request.settings, width: width, height: height,
                                       compare: request.compare, rotation: request.rotation,
                                       faces: request.faces, seed: request.seed, useLUT: useLUT)

        var blurUniforms = uniforms
        blurUniforms.outSize = SIMD2(Float(small.width), Float(small.height))
        draw(buffer, into: small, pipeline: core.blur) { encoder in
            encoder.setFragmentTexture(source, index: 0)
            encoder.setFragmentBytes(&blurUniforms, length: MemoryLayout<PictureUniforms>.stride, index: 0)
        }
        draw(buffer, into: target, pipeline: core.picture) { encoder in
            encoder.setFragmentTexture(source, index: 0)
            encoder.setFragmentTexture(small, index: 1)
            encoder.setFragmentTexture(useLUT ? table : nil, index: 2)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PictureUniforms>.stride, index: 0)
        }
        output = Output(texture: target, blurred: small)
        return output
    }

    /// An upright copy of the unprocessed frame at any size, for the analysers.
    func encodeCopy(_ buffer: any MTLCommandBuffer, source: any MTLTexture, rotation: UInt32,
                    into destination: any MTLTexture) {
        var uniforms = PictureUniforms(settings: .neutral, width: destination.width, height: destination.height,
                                       compare: .enhanced, rotation: rotation, useLUT: false)
        draw(buffer, into: destination, pipeline: core.blur) { encoder in
            encoder.setFragmentTexture(source, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PictureUniforms>.stride, index: 0)
        }
    }

    private func draw(_ buffer: any MTLCommandBuffer, into texture: any MTLTexture,
                      pipeline: any MTLRenderPipelineState,
                      _ bind: (any MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        bind(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
