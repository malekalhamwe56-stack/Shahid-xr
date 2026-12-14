import CoreVideo
import Metal
import ShahidCore

/// Device, queue and pipelines. Immutable after start, so any thread may use it.
final class MetalCore: @unchecked Sendable {
    static let shared: MetalCore? = MetalCore()
    /// Drawables and decoded video.
    static let pixelFormat: MTLPixelFormat = .bgra8Unorm
    /// Processed frames keep 10 bits so grading does not band.
    static let workingFormat: MTLPixelFormat = .rgb10a2Unorm

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let picture: any MTLRenderPipelineState
    let blur: any MTLRenderPipelineState
    let compose: any MTLRenderPipelineState
    let overlay: any MTLRenderPipelineState
    let sphere: any MTLRenderPipelineState
    let sky: any MTLRenderPipelineState
    let mesh: any MTLRenderPipelineState
    /// Stands in for textures that are not there.
    let blank: any MTLTexture

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary()
        else { return nil }

        func pipeline(_ vertex: String, _ fragment: String, format: MTLPixelFormat,
                      blended: Bool = false) -> (any MTLRenderPipelineState)? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = format
            if blended {
                colour.isBlendingEnabled = true
                colour.sourceRGBBlendFactor = .one
                colour.destinationRGBBlendFactor = .oneMinusSourceAlpha
                colour.sourceAlphaBlendFactor = .one
                colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }

        let screen = Self.pixelFormat
        guard let picture = pipeline("video_vertex", "picture_fragment", format: Self.workingFormat),
              let blur = pipeline("video_vertex", "blur_fragment", format: screen),
              let compose = pipeline("stage_vertex", "compose_fragment", format: screen),
              let overlay = pipeline("overlay_vertex", "overlay_fragment", format: screen, blended: true),
              let sphere = pipeline("stage_vertex", "sphere_fragment", format: screen),
              let sky = pipeline("stage_vertex", "sky_fragment", format: screen),
              let mesh = pipeline("mesh_vertex", "mesh_fragment", format: screen, blended: true)
        else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: screen, width: 1, height: 1,
                                                                  mipmapped: false)
        guard let blank = device.makeTexture(descriptor: descriptor) else { return nil }
        let black: [UInt8] = [0, 0, 0, 255]
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: black, bytesPerRow: 4)

        self.device = device
        self.queue = queue
        self.picture = picture
        self.blur = blur
        self.compose = compose
        self.overlay = overlay
        self.sphere = sphere
        self.sky = sky
        self.mesh = mesh
        self.blank = blank
    }

    func makeTarget(width: Int, height: Int, format: MTLPixelFormat) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: max(width, 2), height: max(height, 2), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    func makeTextureCache() -> CVMetalTextureCache? {
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        return cache
    }
}

/// A BGRA pixel buffer seen as a Metal texture without copying.
struct BufferTexture {
    let buffer: CVPixelBuffer
    let holder: CVMetalTexture
    let texture: any MTLTexture

    init?(_ buffer: CVPixelBuffer, cache: CVMetalTextureCache) {
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, buffer, nil, MetalCore.pixelFormat,
            CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &wrapped)
        guard let wrapped, let texture = CVMetalTextureGetTexture(wrapped) else { return nil }
        self.buffer = buffer
        holder = wrapped
        self.texture = texture
    }
}

/// Carries a value that is safe to hand to another thread but not marked so by its type.
struct Transfer<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

enum PixelBuffers {
    static func pool(width: Int, height: Int, format: OSType) -> CVPixelBufferPool? {
        let attributes: [CFString: Any] = [
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferPixelFormatTypeKey: format,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any]()
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        return pool
    }

    static func make(from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        return buffer
    }
}
