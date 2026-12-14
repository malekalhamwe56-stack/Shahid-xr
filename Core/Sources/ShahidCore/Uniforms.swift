import Foundation

/// Must match `PictureUniforms` in VideoShader.metal (192 bytes).
public struct PictureUniforms: Sendable {
    public var face0 = SIMD4<Float>()
    public var face1 = SIMD4<Float>()
    public var face2 = SIMD4<Float>()
    public var face3 = SIMD4<Float>()
    public var outSize = SIMD2<Float>(1, 1)
    public var redOffset = SIMD2<Float>()
    public var blueOffset = SIMD2<Float>()
    public var sharpen: Float = 0
    public var textureBoost: Float = 0
    public var denoise: Float = 0
    public var chromaDenoise: Float = 0
    public var deblock: Float = 0
    public var deband: Float = 0
    public var scratch: Float = 0
    public var localContrast: Float = 0
    public var localShadows: Float = 0
    public var highlightProtection: Float = 0
    public var faceDetail: Float = 0
    public var grain: Float = 0
    public var grainSize: Float = 0
    public var vignette: Float = 0
    public var distortion: Float = 0
    public var redScale: Float = 0
    public var blueScale: Float = 0
    public var seed: Float = 0
    public var lutSize: Float = Float(ColorGrade.tableSize)
    public var reserved: Float = 0
    public var compareMode: UInt32 = 0
    public var rotation: UInt32 = 0
    public var faceCount: UInt32 = 0
    public var useLUT: UInt32 = 0

    public init(settings s: ColorSettings, width: Int, height: Int, compare: CompareMode, rotation: UInt32,
                faces: [SIMD4<Float>] = [], seed: Float = 0, useLUT: Bool) {
        outSize = SIMD2(Float(width), Float(height))
        redOffset = SIMD2(s.redX, s.redY)
        blueOffset = SIMD2(s.blueX, s.blueY)
        sharpen = s.sharpen
        textureBoost = s.texture
        denoise = s.denoise
        chromaDenoise = s.chromaDenoise
        deblock = s.deblock
        deband = s.deband
        scratch = s.scratchRemoval
        localContrast = s.localContrast
        localShadows = s.localShadows
        highlightProtection = s.highlightProtection
        faceDetail = s.faceDetail
        grain = s.grain
        grainSize = s.grainSize
        vignette = s.vignette
        distortion = s.distortion
        redScale = s.redScale
        blueScale = s.blueScale
        self.seed = seed
        compareMode = compare.rawValue
        self.rotation = rotation
        faceCount = UInt32(min(faces.count, 4))
        if faces.count > 0 { face0 = faces[0] }
        if faces.count > 1 { face1 = faces[1] }
        if faces.count > 2 { face2 = faces[2] }
        if faces.count > 3 { face3 = faces[3] }
        self.useLUT = useLUT ? 1 : 0
    }
}

/// The following must match the structs in StageShader.metal.
public struct StageUniforms: Sendable {
    public var areaOrigin = SIMD2<Float>()
    public var areaSize = SIMD2<Float>(1, 1)
    public var destOrigin = SIMD2<Float>()
    public var destSize = SIMD2<Float>(1, 1)
    public var uvOrigin = SIMD2<Float>()
    public var uvSize = SIMD2<Float>(1, 1)
    public var disparity: Float = 0
    public var convergence: Float = 0.5
    public var ambient: Float = 0
    public var hdrGain: Float = 1
    public var anaglyph: UInt32 = 0
    public var reserved: Float = 0

    public init() {}
}

public struct OverlayUniforms: Sendable {
    public var rect = SIMD4<Float>()
    public var drawable = SIMD2<Float>(1, 1)
    public var opacity: Float = 1
    public var reserved: Float = 0

    public init() {}
}

public struct SphereUniforms: Sendable {
    public var basis0 = SIMD4<Float>(1, 0, 0, 0)
    public var basis1 = SIMD4<Float>(0, 1, 0, 0)
    public var basis2 = SIMD4<Float>(0, 0, 1, 0)
    public var areaOrigin = SIMD2<Float>()
    public var areaSize = SIMD2<Float>(1, 1)
    public var uvOrigin = SIMD2<Float>()
    public var uvSize = SIMD2<Float>(1, 1)
    public var tanHalfFov: Float = 1
    public var coverage: Float = 1
    public var reserved = SIMD2<Float>()

    public init() {}
}

public struct SkyUniforms: Sendable {
    public var basis0 = SIMD4<Float>(1, 0, 0, 0)
    public var basis1 = SIMD4<Float>(0, 1, 0, 0)
    public var basis2 = SIMD4<Float>(0, 0, 1, 0)
    public var top = SIMD4<Float>()
    public var horizon = SIMD4<Float>()
    public var ground = SIMD4<Float>()
    public var accent = SIMD4<Float>()
    public var glow = SIMD4<Float>()
    public var areaOrigin = SIMD2<Float>()
    public var areaSize = SIMD2<Float>(1, 1)
    public var tanHalfFov: Float = 1
    public var time: Float = 0
    public var stars: Float = 0
    public var mountains: Float = 0
    public var waves: Float = 0
    public var grid: Float = 0
    public var city: Float = 0
    public var backdrop: Float = 0

    public init() {}
}

public struct MeshVertex: Sendable, Equatable {
    public var position: SIMD4<Float>
    public var info: SIMD4<Float>

    public init(_ position: SIMD3<Float>, u: Float = 0, v: Float = 0, kind: Float, shade: Float = 1) {
        self.position = SIMD4(position.x, position.y, position.z, 1)
        info = SIMD4(u, v, kind, shade)
    }
}

public struct MeshUniforms: Sendable {
    public var column0 = SIMD4<Float>(1, 0, 0, 0)
    public var column1 = SIMD4<Float>(0, 1, 0, 0)
    public var column2 = SIMD4<Float>(0, 0, 1, 0)
    public var column3 = SIMD4<Float>(0, 0, 0, 1)
    public var glow = SIMD4<Float>()
    public var uvOrigin = SIMD2<Float>()
    public var uvSize = SIMD2<Float>(1, 1)

    public init() {}
}
