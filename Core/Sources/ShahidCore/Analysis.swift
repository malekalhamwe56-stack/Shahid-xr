import Foundation

/// Simple measurements of one frame, from a small copy of it.
public struct ImageStats: Sendable, Equatable {
    public var meanLuma: Float
    public var lowLuma: Float     // 2nd percentile
    public var highLuma: Float    // 98th percentile
    public var saturation: Float
    public var meanRed: Float
    public var meanGreen: Float
    public var meanBlue: Float
    public var motion: Float      // mean change against the previous sample
    public var noise: Float       // fine detail in flat areas

    public init(meanLuma: Float = 0.5, lowLuma: Float = 0, highLuma: Float = 1, saturation: Float = 0.3,
                meanRed: Float = 0.5, meanGreen: Float = 0.5, meanBlue: Float = 0.5,
                motion: Float = 0, noise: Float = 0) {
        self.meanLuma = meanLuma
        self.lowLuma = lowLuma
        self.highLuma = highLuma
        self.saturation = saturation
        self.meanRed = meanRed
        self.meanGreen = meanGreen
        self.meanBlue = meanBlue
        self.motion = motion
        self.noise = noise
    }

    /// `pixels` are BGRA bytes, `width * height` of them.
    public static func measure(bgra pixels: [UInt8], width: Int, height: Int,
                               previousLuma: inout [Float]) -> ImageStats {
        let count = width * height
        guard count > 0, pixels.count >= count * 4 else { return ImageStats() }
        var luma = [Float](repeating: 0, count: count)
        var histogram = [Int](repeating: 0, count: 256)
        var red: Float = 0, green: Float = 0, blue: Float = 0, saturation: Float = 0
        for i in 0..<count {
            let b = Float(pixels[i * 4]) / 255, g = Float(pixels[i * 4 + 1]) / 255, r = Float(pixels[i * 4 + 2]) / 255
            let y = r * 0.2126 + g * 0.7152 + b * 0.0722
            luma[i] = y
            histogram[min(Int(y * 255), 255)] += 1
            red += r; green += g; blue += b
            let high = max(r, g, b)
            saturation += high > 0.04 ? (high - min(r, g, b)) / high : 0
        }
        func percentile(_ share: Float) -> Float {
            var seen = 0
            let wanted = Int(Float(count) * share)
            for (value, number) in histogram.enumerated() {
                seen += number
                if seen > wanted { return Float(value) / 255 }
            }
            return 1
        }
        var motion: Float = 0
        if previousLuma.count == count {
            for i in 0..<count { motion += abs(luma[i] - previousLuma[i]) }
            motion /= Float(count)
        }
        previousLuma = luma
        var noise: Float = 0
        var flat = 0
        if width > 2, height > 2 {
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    let around = (luma[i - 1] + luma[i + 1] + luma[i - width] + luma[i + width]) / 4
                    let difference = abs(luma[i] - around)
                    if difference < 0.04 {
                        noise += difference
                        flat += 1
                    }
                }
            }
        }
        let n = Float(count)
        return ImageStats(meanLuma: luma.reduce(0, +) / n, lowLuma: percentile(0.02), highLuma: percentile(0.98),
                          saturation: saturation / n, meanRed: red / n, meanGreen: green / n, meanBlue: blue / n,
                          motion: motion, noise: flat > 0 ? noise / Float(flat) : 0)
    }
}

public enum SceneTag: String, Codable, Sendable, CaseIterable {
    case night, daylight, dark, lowLight, faces, landscape, action, animation, highMotion

    public var english: String {
        switch self {
        case .night: "Night"
        case .daylight: "Daylight"
        case .dark: "Dark"
        case .lowLight: "Low light"
        case .faces: "Faces"
        case .landscape: "Landscape"
        case .action: "Action"
        case .animation: "Animation"
        case .highMotion: "Fast motion"
        }
    }

    public var arabic: String {
        switch self {
        case .night: "ليل"
        case .daylight: "نهار"
        case .dark: "مشهد معتم"
        case .lowLight: "إضاءة ضعيفة"
        case .faces: "وجوه"
        case .landscape: "مناظر طبيعية"
        case .action: "حركة"
        case .animation: "رسوم متحركة"
        case .highMotion: "حركة سريعة"
        }
    }
}

public enum SceneClassifier {
    /// Combines frame measurements, classifier labels (identifier and confidence) and the face count.
    public static func tags(stats: ImageStats, labels: [(String, Float)], faces: Int) -> Set<SceneTag> {
        var tags: Set<SceneTag> = []
        func seen(_ words: [String], minimum: Float = 0.25) -> Bool {
            labels.contains { label, confidence in
                confidence >= minimum && words.contains { label.lowercased().contains($0) }
            }
        }
        if stats.meanLuma < 0.18 { tags.insert(.dark) }
        if stats.meanLuma < 0.28, stats.highLuma < 0.75 { tags.insert(.lowLight) }
        if seen(["night", "star", "moon"]) || (stats.meanLuma < 0.16 && stats.highLuma > 0.6) { tags.insert(.night) }
        if stats.meanLuma > 0.4, seen(["outdoor", "sky", "sun", "blue_sky", "daytime"]) { tags.insert(.daylight) }
        if faces > 0 { tags.insert(.faces) }
        if seen(["mountain", "landscape", "ocean", "beach", "forest", "sky", "field", "lake", "nature"]) {
            tags.insert(.landscape)
        }
        if seen(["cartoon", "animation", "anime", "drawing", "illustration", "art"], minimum: 0.35) {
            tags.insert(.animation)
        }
        if stats.motion > 0.09 { tags.insert(.highMotion) }
        if stats.motion > 0.14 || (stats.motion > 0.08 && seen(["fire", "explosion", "car", "sport", "weapon"])) {
            tags.insert(.action)
        }
        return tags
    }
}

/// Chooses picture adjustments from what is on screen, changing slowly so colours do not jump.
public struct AutoDirector: Sendable {
    public private(set) var current = ColorSettings()
    private var started = false

    public init() {}

    /// The adjustment wanted for this moment, on top of the user's own settings.
    public static func target(stats: ImageStats, tags: Set<SceneTag>, gaming: Bool = false) -> ColorSettings {
        var s = ColorSettings()
        // Stretch a narrow tonal range.
        if stats.highLuma < 0.85, stats.meanLuma > 0.12 { s.whites = min((0.85 - stats.highLuma) * 1.5, 0.6) }
        if stats.lowLuma > 0.08 { s.blacks = -min((stats.lowLuma - 0.08) * 2, 0.6) }
        // Remove a mild colour cast; strong casts are usually intentional.
        let average = max((stats.meanRed + stats.meanGreen + stats.meanBlue) / 3, 0.001)
        let warmCast = (stats.meanRed - stats.meanBlue) / average
        if abs(warmCast) < 0.35 { s.temperature = -warmCast * 0.3 }
        if stats.saturation < 0.18, stats.saturation > 0.02 { s.vibrance = 0.25 }
        if tags.contains(.dark) || tags.contains(.night) {
            s.shadows = 0.18
            s.deband = 0.35
            s.highlights = -0.1
        }
        if tags.contains(.lowLight) { s.denoise = 0.35; s.chromaDenoise = 0.5 }
        if stats.noise > 0.012 { s.denoise = max(s.denoise, min((stats.noise - 0.012) * 40, 0.6)) }
        if tags.contains(.faces) { s.faceDetail = 0.35 }
        if tags.contains(.landscape) { s.localContrast = 0.25; s.vibrance = max(s.vibrance, 0.15) }
        if tags.contains(.animation) { s.deband = 0.6; s.sharpen = 0.35 }
        if !tags.contains(.lowLight), !tags.contains(.animation) { s.sharpen = max(s.sharpen, 0.2) }
        if gaming { s.denoise = 0; s.deband = 0; s.chromaDenoise = 0; s.shadows = max(s.shadows, 0.2) }
        return s
    }

    /// Moves a fraction towards the target; jumps on the first call.
    public mutating func update(toward target: ColorSettings, rate: Float = 0.25) {
        guard started else {
            current = target
            started = true
            return
        }
        func mix(_ a: inout Float, _ b: Float) { a += (b - a) * rate }
        mix(&current.whites, target.whites)
        mix(&current.blacks, target.blacks)
        mix(&current.temperature, target.temperature)
        mix(&current.vibrance, target.vibrance)
        mix(&current.shadows, target.shadows)
        mix(&current.highlights, target.highlights)
        mix(&current.deband, target.deband)
        mix(&current.denoise, target.denoise)
        mix(&current.chromaDenoise, target.chromaDenoise)
        mix(&current.faceDetail, target.faceDetail)
        mix(&current.localContrast, target.localContrast)
        mix(&current.sharpen, target.sharpen)
    }

    public mutating func reset() {
        current = ColorSettings()
        started = false
    }

    /// The user's settings with the automatic adjustment added on top.
    public static func combine(_ user: ColorSettings, _ auto: ColorSettings) -> ColorSettings {
        var r = user
        func add(_ a: inout Float, _ b: Float, _ low: Float = -1, _ high: Float = 1) { a = min(max(a + b, low), high) }
        add(&r.whites, auto.whites)
        add(&r.blacks, auto.blacks)
        add(&r.temperature, auto.temperature)
        add(&r.vibrance, auto.vibrance)
        add(&r.shadows, auto.shadows)
        add(&r.highlights, auto.highlights)
        r.deband = max(r.deband, auto.deband)
        r.denoise = max(r.denoise, auto.denoise)
        r.chromaDenoise = max(r.chromaDenoise, auto.chromaDenoise)
        r.faceDetail = max(r.faceDetail, auto.faceDetail)
        r.localContrast = max(r.localContrast, auto.localContrast)
        r.sharpen = max(r.sharpen, auto.sharpen)
        return r
    }
}

/// Smooths the camera path of shaky footage. Offsets are in fractions of the frame.
public struct Stabilizer: Sendable {
    private var path = SIMD2<Float>()
    private var smooth = SIMD2<Float>()

    public init() {}

    /// Real time: `movement` is how far the picture moved since the last frame.
    /// Returns the shift to apply, limited to the crop margin.
    public mutating func step(movement: SIMD2<Float>, strength: Float, margin: Float) -> SIMD2<Float> {
        path += movement
        let follow = 1 - min(max(strength, 0), 1) * 0.92
        smooth += (path - smooth) * follow
        var correction = smooth - path
        correction.x = min(max(correction.x, -margin), margin)
        correction.y = min(max(correction.y, -margin), margin)
        // Never drift further from the real path than the crop allows.
        smooth = path + correction
        return correction
    }

    public mutating func reset() {
        path = SIMD2()
        smooth = SIMD2()
    }

    /// Offline: smoothing that can also look ahead.
    public static func corrections(movements: [SIMD2<Float>], radius: Int, margin: Float) -> [SIMD2<Float>] {
        var path: [SIMD2<Float>] = []
        var sum = SIMD2<Float>()
        for movement in movements {
            sum += movement
            path.append(sum)
        }
        return path.indices.map { i in
            let low = max(i - radius, 0), high = min(i + radius, path.count - 1)
            var average = SIMD2<Float>()
            for j in low...high { average += path[j] }
            average /= Float(high - low + 1)
            var correction = average - path[i]
            correction.x = min(max(correction.x, -margin), margin)
            correction.y = min(max(correction.y, -margin), margin)
            return correction
        }
    }
}

public enum SmartCrop {
    /// Where to centre a crop so the interesting part stays visible. `focus` is 0...1.
    public static func origin(focus: Float, cropSize: Float) -> Float {
        min(max(focus - cropSize / 2, 0), max(1 - cropSize, 0))
    }
}
