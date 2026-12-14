import Foundation

public struct RGB: Codable, Sendable, Equatable {
    public var r: Float
    public var g: Float
    public var b: Float

    public init(_ r: Float = 0, _ g: Float = 0, _ b: Float = 0) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var vector: SIMD3<Float> { SIMD3(r, g, b) }
}

/// Offsets of a tone curve at 25 %, 50 % and 75 % input. Black and white stay fixed.
public struct Curve: Codable, Sendable, Equatable {
    public var low: Float = 0
    public var mid: Float = 0
    public var high: Float = 0

    public init(low: Float = 0, mid: Float = 0, high: Float = 0) {
        self.low = low
        self.mid = mid
        self.high = high
    }

    public var isFlat: Bool { low == 0 && mid == 0 && high == 0 }

    /// Catmull-Rom through (0,0), the three points and (1,1).
    public func value(_ x: Float) -> Float {
        if isFlat { return x }
        let points: [Float] = [0, 0.25 + low, 0.5 + mid, 0.75 + high, 1]
        let t = min(max(x, 0), 1) * 4
        let i = min(Int(t), 3)
        let f = t - Float(i)
        let p0 = i > 0 ? points[i - 1] : 2 * points[0] - points[1]
        let p1 = points[i]
        let p2 = points[i + 1]
        let p3 = i < 3 ? points[i + 2] : 2 * points[4] - points[3]
        let a = 2 * p1
        let b = (p2 - p0) * f
        let c = (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
        let d = (3 * p1 - p0 - 3 * p2 + p3) * f * f * f
        return min(max((a + b + c + d) / 2, 0), 1)
    }
}

/// Adjustment of one hue range. All values -1...1.
public struct HueBand: Codable, Sendable, Equatable {
    public var hue: Float = 0
    public var saturation: Float = 0
    public var luminance: Float = 0

    public init() {}

    public var isNeutral: Bool { hue == 0 && saturation == 0 && luminance == 0 }

    public static let centres: [Float] = [0, 30, 60, 120, 180, 240, 280, 320]
    public static let english = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
    public static let arabic = ["أحمر", "برتقالي", "أصفر", "أخضر", "سماوي", "أزرق", "بنفسجي", "وردي"]
}

/// Picture adjustments. Zero means "unchanged" for every value except gamma (1).
public struct ColorSettings: Codable, Sendable, Equatable {
    // Colour grade, baked into a 3D lookup table.
    public var exposure: Float = 0
    public var brightness: Float = 0
    public var contrast: Float = 0
    public var saturation: Float = 0
    public var vibrance: Float = 0
    public var temperature: Float = 0
    public var tint: Float = 0
    public var highlights: Float = 0
    public var shadows: Float = 0
    public var whites: Float = 0
    public var blacks: Float = 0
    public var gamma: Float = 1
    public var hue: Float = 0
    /// Colour wheels: shadows, midtones, highlights.
    public var lift = RGB()
    public var mid = RGB()
    public var gain = RGB()
    public var master = Curve()
    public var red = Curve()
    public var green = Curve()
    public var blue = Curve()
    public var bands = [HueBand](repeating: HueBand(), count: 8)
    // Film look.
    public var fade: Float = 0
    public var rolloff: Float = 0
    public var shadowTint = RGB()
    public var highlightTint = RGB()
    /// Clips near-black noise to true black (positive) or lifts it (negative).
    public var blackLevel: Float = 0
    public var blueReduction: Float = 0
    /// Name of an imported .cube table and how strongly it is applied.
    public var lutName = ""
    public var lutStrength: Float = 1

    // Spatial processing, done per pixel on the GPU.
    public var sharpen: Float = 0
    public var texture: Float = 0
    public var denoise: Float = 0
    public var chromaDenoise: Float = 0
    public var deblock: Float = 0
    public var deband: Float = 0
    public var scratchRemoval: Float = 0
    public var localContrast: Float = 0
    public var localShadows: Float = 0
    public var highlightProtection: Float = 0.5
    public var faceDetail: Float = 0
    public var grain: Float = 0
    public var grainSize: Float = 0.3
    public var vignette: Float = 0
    /// Extra brightness for highlights when the display has headroom. Not real HDR.
    public var hdrBoost: Float = 0
    /// Software lens compensation: radial distortion and lateral colour.
    public var distortion: Float = 0
    public var redScale: Float = 0
    public var blueScale: Float = 0
    /// Software RGB alignment, in output pixels.
    public var redX: Float = 0
    public var redY: Float = 0
    public var blueX: Float = 0
    public var blueY: Float = 0

    public init() {}

    public static let neutral = ColorSettings()

    /// The parts that change the lookup table.
    public var gradeKey: ColorSettings {
        var key = self
        key.sharpen = 0; key.texture = 0; key.denoise = 0; key.chromaDenoise = 0
        key.deblock = 0; key.deband = 0; key.scratchRemoval = 0; key.localContrast = 0
        key.localShadows = 0; key.highlightProtection = 0; key.faceDetail = 0; key.grain = 0
        key.grainSize = 0; key.vignette = 0; key.hdrBoost = 0; key.distortion = 0
        key.redScale = 0; key.blueScale = 0; key.redX = 0; key.redY = 0; key.blueX = 0; key.blueY = 0
        return key
    }
}

/// A 3D colour lookup table with `size` steps per channel, red fastest.
public struct CubeLUT: Sendable, Equatable {
    public let size: Int
    public let values: [SIMD3<Float>]

    public init?(size: Int, values: [SIMD3<Float>]) {
        guard size >= 2, size <= 65, values.count == size * size * size else { return nil }
        self.size = size
        self.values = values
    }

    /// Reads the Adobe/Resolve `.cube` text format (3D tables only).
    public init?(cube text: String) {
        var size = 0
        var low = SIMD3<Float>(repeating: 0)
        var high = SIMD3<Float>(repeating: 1)
        var values: [SIMD3<Float>] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") { continue }
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.first == "LUT_1D_SIZE" { return nil }
            if parts.first == "LUT_3D_SIZE", parts.count == 2 {
                size = Int(parts[1]) ?? 0
                continue
            }
            let isDomain = parts.first == "DOMAIN_MIN" || parts.first == "DOMAIN_MAX"
            let numbers = parts.dropFirst(isDomain ? 1 : 0).compactMap { Float($0) }
            guard numbers.count == 3 else { return nil }
            let vector = SIMD3(numbers[0], numbers[1], numbers[2])
            if parts.first == "DOMAIN_MIN" { low = vector }
            else if parts.first == "DOMAIN_MAX" { high = vector }
            else { values.append(vector) }
            if values.count > 65 * 65 * 65 { return nil }
        }
        let range = high - low
        guard range.x > 0, range.y > 0, range.z > 0 else { return nil }
        // Domain scaling applies to the input; outputs are stored as they are.
        guard low == SIMD3(repeating: 0), high == SIMD3(repeating: 1) else { return nil }
        self.init(size: size, values: values)
    }

    public func sample(_ colour: SIMD3<Float>) -> SIMD3<Float> {
        let top = Float(size - 1)
        let p = simdClamp(colour, 0, 1) * top
        let x0 = Int(p.x), y0 = Int(p.y), z0 = Int(p.z)
        let x1 = min(x0 + 1, size - 1), y1 = min(y0 + 1, size - 1), z1 = min(z0 + 1, size - 1)
        let f = SIMD3(p.x - Float(x0), p.y - Float(y0), p.z - Float(z0))
        func at(_ x: Int, _ y: Int, _ z: Int) -> SIMD3<Float> { values[x + y * size + z * size * size] }
        let c00 = at(x0, y0, z0) * (1 - f.x) + at(x1, y0, z0) * f.x
        let c10 = at(x0, y1, z0) * (1 - f.x) + at(x1, y1, z0) * f.x
        let c01 = at(x0, y0, z1) * (1 - f.x) + at(x1, y0, z1) * f.x
        let c11 = at(x0, y1, z1) * (1 - f.x) + at(x1, y1, z1) * f.x
        return (c00 * (1 - f.y) + c10 * f.y) * (1 - f.z) + (c01 * (1 - f.y) + c11 * f.y) * f.z
    }
}

@inline(__always)
func simdClamp(_ v: SIMD3<Float>, _ low: Float, _ high: Float) -> SIMD3<Float> {
    SIMD3(min(max(v.x, low), high), min(max(v.y, low), high), min(max(v.z, low), high))
}

public enum ColorGrade {
    public static func luma(_ c: SIMD3<Float>) -> Float {
        c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722
    }

    private static func power(_ c: SIMD3<Float>, _ e: Float) -> SIMD3<Float> {
        SIMD3(powf(max(c.x, 0), e), powf(max(c.y, 0), e), powf(max(c.z, 0), e))
    }

    /// Grades one colour with components in 0...1.
    public static func apply(_ input: SIMD3<Float>, _ s: ColorSettings) -> SIMD3<Float> {
        var c = input
        if s.exposure != 0 {
            c = power(power(c, 2.2) * powf(2, s.exposure), 1 / 2.2)
        }
        c *= SIMD3(1 + 0.15 * s.temperature, 1 - 0.12 * s.tint, 1 - 0.15 * s.temperature)

        let blackPoint = -0.1 * s.blacks
        let whitePoint = 1 - 0.1 * s.whites
        c = (c - SIMD3(repeating: blackPoint)) / (whitePoint - blackPoint)

        // Shadow and highlight curves leave pure black and pure white where they are.
        let y = min(max(luma(c), 0), 1)
        let shadowWeight = 6.75 * y * (1 - y) * (1 - y)
        let highlightWeight = 6.75 * y * y * (1 - y)
        c += SIMD3(repeating: 0.2 * (s.shadows * shadowWeight + s.highlights * highlightWeight))

        c = (c - SIMD3(repeating: 0.5)) * (1 + s.contrast) + SIMD3(repeating: 0.5)
        c += SIMD3(repeating: 0.25 * s.brightness)
        if s.gamma != 1, s.gamma > 0 { c = power(c, 1 / s.gamma) }

        // Colour wheels.
        if s.lift != RGB() || s.mid != RGB() || s.gain != RGB() {
            c = c * (SIMD3(repeating: 1) + s.gain.vector * 0.3)
                + s.lift.vector * 0.2 * (SIMD3(repeating: 1) - simdClamp(c, 0, 1))
            let e = SIMD3<Float>(powf(2, -s.mid.r), powf(2, -s.mid.g), powf(2, -s.mid.b))
            c = SIMD3(powf(max(c.x, 0), e.x), powf(max(c.y, 0), e.y), powf(max(c.z, 0), e.z))
        }

        c = simdClamp(c, 0, 1)
        c = SIMD3(s.red.value(s.master.value(c.x)),
                  s.green.value(s.master.value(c.y)),
                  s.blue.value(s.master.value(c.z)))

        let spread = max(c.x, c.y, c.z) - min(c.x, c.y, c.z)
        let amount = (1 + s.saturation) * (1 + s.vibrance * (1 - min(max(spread, 0), 1)))
        let grey = SIMD3<Float>(repeating: luma(c))
        c = grey + (c - grey) * amount

        if s.hue != 0 {
            let angle = s.hue * .pi
            let axis = SIMD3<Float>(repeating: 0.57735027)
            let cross = SIMD3(axis.y * c.z - axis.z * c.y, axis.z * c.x - axis.x * c.z, axis.x * c.y - axis.y * c.x)
            let dot = (axis * c).sum()
            c = c * cosf(angle) + cross * sinf(angle) + axis * dot * (1 - cosf(angle))
        }
        c = simdClamp(c, 0, 1)
        if s.bands.contains(where: { !$0.isNeutral }) { c = applyBands(c, s.bands) }

        // Film look.
        if s.shadowTint != RGB() || s.highlightTint != RGB() {
            let level = luma(c)
            c += s.shadowTint.vector * 0.2 * (1 - level) * (1 - level) + s.highlightTint.vector * 0.2 * level * level
        }
        if s.rolloff > 0 {
            // Bends the top of the range so highlights keep shape.
            let knee: Float = 1 - 0.4 * s.rolloff
            let ceiling: Float = 1 - 0.08 * s.rolloff
            func soft(_ v: Float) -> Float {
                v <= knee ? v : knee + (ceiling - knee) * (1 - expf(-(v - knee) / max(ceiling - knee, 0.001)))
            }
            c = SIMD3(soft(c.x), soft(c.y), soft(c.z))
        }
        if s.fade > 0 { c = c * (1 - 0.15 * s.fade) + SIMD3(repeating: 0.1 * s.fade) }

        if s.blackLevel > 0 {
            let floor = 0.08 * s.blackLevel
            c = (c - SIMD3(repeating: floor)) / (1 - floor)
            c = SIMD3(max(c.x, 0), max(c.y, 0), max(c.z, 0))
        } else if s.blackLevel < 0 {
            let floor = -0.08 * s.blackLevel
            c = c * (1 - floor) + SIMD3(repeating: floor)
        }
        if s.blueReduction > 0 {
            c *= SIMD3(1, 1 - 0.18 * s.blueReduction, 1 - 0.6 * s.blueReduction)
        }
        return simdClamp(c, 0, 1)
    }

    static func applyBands(_ c: SIMD3<Float>, _ bands: [HueBand]) -> SIMD3<Float> {
        let high = max(c.x, c.y, c.z)
        let low = min(c.x, c.y, c.z)
        let delta = high - low
        guard delta > 0.001 else { return c }
        var degrees: Float
        if high == c.x { degrees = 60 * ((c.y - c.z) / delta) }
        else if high == c.y { degrees = 60 * ((c.z - c.x) / delta + 2) }
        else { degrees = 60 * ((c.x - c.y) / delta + 4) }
        if degrees < 0 { degrees += 360 }
        var lightness = (high + low) / 2
        var saturation = delta / max(1 - abs(2 * lightness - 1), 0.001)

        // Blend the two bands on either side of this hue.
        let centres = HueBand.centres
        var index = centres.lastIndex(where: { $0 <= degrees }) ?? 7
        if index >= bands.count { index = 0 }
        let next = (index + 1) % 8
        let start = centres[index]
        let end = next == 0 ? 360 : centres[next]
        let t = min(max((degrees - start) / (end - start), 0), 1)
        let a = bands[index], b = bands[next]
        let shift = a.hue * (1 - t) + b.hue * t
        let scale = a.saturation * (1 - t) + b.saturation * t
        let lift = a.luminance * (1 - t) + b.luminance * t

        degrees = fmodf(degrees + shift * 30 + 360, 360)
        saturation = min(max(saturation * (1 + scale), 0), 1)
        lightness = min(max(lightness + lift * 0.25 * min(delta * 2, 1), 0), 1)

        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let x = chroma * (1 - abs(fmodf(degrees / 60, 2) - 1))
        let m = lightness - chroma / 2
        let rgb: SIMD3<Float>
        switch Int(degrees / 60) % 6 {
        case 0: rgb = SIMD3(chroma, x, 0)
        case 1: rgb = SIMD3(x, chroma, 0)
        case 2: rgb = SIMD3(0, chroma, x)
        case 3: rgb = SIMD3(0, x, chroma)
        case 4: rgb = SIMD3(x, 0, chroma)
        default: rgb = SIMD3(chroma, 0, x)
        }
        return rgb + SIMD3(repeating: m)
    }

    public static let tableSize = 33

    /// RGBA table for the GPU, red fastest.
    public static func table(for settings: ColorSettings, imported: CubeLUT? = nil) -> [Float] {
        let n = tableSize
        var result = [Float](repeating: 1, count: n * n * n * 4)
        let step = 1 / Float(n - 1)
        let strength = min(max(settings.lutStrength, 0), 1)
        var index = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    var c = apply(SIMD3(Float(r), Float(g), Float(b)) * step, settings)
                    if let imported, strength > 0 {
                        c = c * (1 - strength) + simdClamp(imported.sample(c), 0, 1) * strength
                    }
                    result[index] = c.x
                    result[index + 1] = c.y
                    result[index + 2] = c.z
                    index += 4
                }
            }
        }
        return result
    }
}
