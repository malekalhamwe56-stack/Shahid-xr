import Foundation

/// Picture adjustments. Zero means "unchanged" for every value except gamma (1).
public struct ColorSettings: Codable, Sendable, Equatable {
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
    public var sharpen: Float = 0
    public var denoise: Float = 0
    /// Software RGB alignment, in output pixels.
    public var redX: Float = 0
    public var redY: Float = 0
    public var blueX: Float = 0
    public var blueY: Float = 0

    public init() {}

    public static let neutral = ColorSettings()
}

public struct ColorPreset: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var english: String
    public var arabic: String
    public var settings: ColorSettings

    public init(id: String, english: String, arabic: String, settings: ColorSettings) {
        self.id = id
        self.english = english
        self.arabic = arabic
        self.settings = settings
    }

    /// Applies the look but keeps the user's RGB alignment, which belongs to the glasses.
    public func applied(over current: ColorSettings) -> ColorSettings {
        var result = settings
        result.redX = current.redX
        result.redY = current.redY
        result.blueX = current.blueX
        result.blueY = current.blueY
        return result
    }

    public static let builtIn: [ColorPreset] = [
        preset("natural", "Natural", "طبيعي") { _ in },
        preset("cinema", "Cinema", "سينما") {
            $0.contrast = 0.08; $0.saturation = -0.04; $0.temperature = 0.08; $0.gamma = 0.96
        },
        preset("vivid", "Vivid", "حيوي") {
            $0.contrast = 0.12; $0.vibrance = 0.35; $0.saturation = 0.08; $0.sharpen = 0.25
        },
        preset("night", "Night", "ليلي") {
            $0.brightness = -0.08; $0.shadows = 0.2; $0.highlights = -0.3; $0.temperature = 0.35
        },
        preset("warm", "Warm", "دافئ") { $0.temperature = 0.4; $0.tint = 0.03 },
        preset("anime", "Animation", "رسوم متحركة") {
            $0.vibrance = 0.3; $0.contrast = 0.06; $0.sharpen = 0.45; $0.denoise = 0.25
        },
        preset("documentary", "Documentary", "وثائقي") {
            $0.sharpen = 0.3; $0.shadows = 0.1; $0.vibrance = 0.1
        },
        preset("mono", "Black and White", "أبيض وأسود") { $0.saturation = -1; $0.contrast = 0.15 }
    ]

    private static func preset(_ id: String, _ english: String, _ arabic: String,
                               _ change: (inout ColorSettings) -> Void) -> ColorPreset {
        var settings = ColorSettings()
        change(&settings)
        return ColorPreset(id: id, english: english, arabic: arabic, settings: settings)
    }
}

public enum CompareMode: UInt32, Codable, Sendable, CaseIterable {
    case enhanced = 0
    case original = 1
    case split = 2
}

public enum SourceLayout: String, Codable, Sendable, CaseIterable {
    case flat
    case sideBySide
    case topBottom

    /// Part of the source frame belonging to one eye (0 left, 1 right), in 0...1 units.
    public func crop(eye: Int) -> (x: Float, y: Float, width: Float, height: Float) {
        let second: Float = eye == 0 ? 0 : 0.5
        switch self {
        case .flat: return (0, 0, 1, 1)
        case .sideBySide: return (second, 0, 0.5, 1)
        case .topBottom: return (0, second, 1, 0.5)
        }
    }
}

public enum AspectChoice: String, Codable, Sendable, CaseIterable {
    case source
    case r16x9
    case r21x9
    case r32x9

    public var ratio: Float? {
        switch self {
        case .source: nil
        case .r16x9: 16.0 / 9.0
        case .r21x9: 21.0 / 9.0
        case .r32x9: 32.0 / 9.0
        }
    }
}

public struct ScreenSetup: Codable, Sendable, Equatable {
    /// 0.3 ... 1 of the largest size that fits.
    public var size: Float = 1
    /// -1 ... 1 of the free space.
    public var horizontal: Float = 0
    public var vertical: Float = 0
    public var aspect: AspectChoice = .source
    /// Fill crops the source to the chosen shape; otherwise it is fitted inside the display.
    public var fill = false
    public var layout: SourceLayout = .flat

    public init() {}
}

public struct PixelRect: Sendable, Equatable {
    public var x, y, width, height: Float
    public init(x: Float, y: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct Placement: Sendable, Equatable {
    /// Where the picture goes, in drawable pixels.
    public var destination: PixelRect
    /// Which part of the source is shown, in 0...1 units.
    public var source: PixelRect
}

public enum ScreenLayout {
    /// A very wide output means the glasses are in side-by-side mode: one half per eye.
    public static func isSideBySideOutput(width: Float, height: Float) -> Bool {
        height > 0 && width / height > 3
    }

    /// One placement for a normal display, two for a side-by-side output.
    public static func placements(videoWidth: Float, videoHeight: Float,
                                  drawableWidth: Float, drawableHeight: Float,
                                  setup: ScreenSetup) -> [Placement] {
        guard videoWidth > 0, videoHeight > 0, drawableWidth > 0, drawableHeight > 0 else { return [] }
        let stereo = isSideBySideOutput(width: drawableWidth, height: drawableHeight)
        let eyeWidth = stereo ? drawableWidth / 2 : drawableWidth
        return (0..<(stereo ? 2 : 1)).map { eye in
            var placement = place(videoWidth: videoWidth, videoHeight: videoHeight,
                                  areaWidth: eyeWidth, areaHeight: drawableHeight,
                                  setup: setup, eye: eye)
            placement.destination.x += Float(eye) * eyeWidth
            return placement
        }
    }

    private static func place(videoWidth: Float, videoHeight: Float,
                              areaWidth: Float, areaHeight: Float,
                              setup: ScreenSetup, eye: Int) -> Placement {
        let crop = setup.layout.crop(eye: eye)
        var source = PixelRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)

        // Full-resolution 3D frames: each eye's part already has the right shape.
        // Half-resolution frames are squeezed, so their shape is that of the whole frame.
        var contentAspect = (videoWidth * crop.width) / (videoHeight * crop.height)
        if setup.layout == .sideBySide, contentAspect < 1.3 { contentAspect *= 2 }
        if setup.layout == .topBottom, contentAspect > 2.6 { contentAspect /= 2 }

        // With fill, the chosen ratio frames the screen and the source is cropped to it.
        // Without fill, the whole picture is letterboxed inside a screen of that ratio.
        var shape = contentAspect
        var frameWidth = areaWidth
        var frameHeight = areaHeight
        if let ratio = setup.aspect.ratio {
            if setup.fill {
                shape = ratio
                if contentAspect > ratio {
                    let keep = ratio / contentAspect
                    source.x += source.width * (1 - keep) / 2
                    source.width *= keep
                } else {
                    let keep = contentAspect / ratio
                    source.y += source.height * (1 - keep) / 2
                    source.height *= keep
                }
            } else {
                frameWidth = min(areaWidth, areaHeight * ratio)
                frameHeight = frameWidth / ratio
            }
        }

        let size = min(max(setup.size, 0.3), 1)
        var width = min(frameWidth, frameHeight * shape)
        var height = width / shape
        width *= size
        height *= size

        let freeX = (areaWidth - width) / 2
        let freeY = (areaHeight - height) / 2
        let x = freeX + freeX * min(max(setup.horizontal, -1), 1)
        let y = freeY + freeY * min(max(setup.vertical, -1), 1)
        return Placement(destination: PixelRect(x: x, y: y, width: width, height: height), source: source)
    }

    /// Clockwise quarter turns needed to show a track with this preferred transform.
    public static func quarterTurns(a: Double, b: Double) -> UInt32 {
        let turns = Int((atan2(b, a) / (Double.pi / 2)).rounded())
        return UInt32((turns + 4) % 4)
    }
}

/// Must match `VideoUniforms` in VideoShader.metal (120 bytes).
public struct VideoUniforms: Sendable {
    public var destOrigin = SIMD2<Float>(0, 0)
    public var destSize = SIMD2<Float>(1, 1)
    public var uvOrigin = SIMD2<Float>(0, 0)
    public var uvSize = SIMD2<Float>(1, 1)
    public var redOffset = SIMD2<Float>(0, 0)
    public var blueOffset = SIMD2<Float>(0, 0)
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
    public var sharpen: Float = 0
    public var denoise: Float = 0
    public var splitX: Float = 0
    public var compareMode: UInt32 = 0
    public var rotation: UInt32 = 0

    public init(settings: ColorSettings, placement: Placement, compare: CompareMode, rotation: UInt32) {
        destOrigin = SIMD2(placement.destination.x, placement.destination.y)
        destSize = SIMD2(placement.destination.width, placement.destination.height)
        uvOrigin = SIMD2(placement.source.x, placement.source.y)
        uvSize = SIMD2(placement.source.width, placement.source.height)
        redOffset = SIMD2(settings.redX, settings.redY)
        blueOffset = SIMD2(settings.blueX, settings.blueY)
        exposure = settings.exposure
        brightness = settings.brightness
        contrast = settings.contrast
        saturation = settings.saturation
        vibrance = settings.vibrance
        temperature = settings.temperature
        tint = settings.tint
        highlights = settings.highlights
        shadows = settings.shadows
        whites = settings.whites
        blacks = settings.blacks
        gamma = settings.gamma
        hue = settings.hue
        sharpen = settings.sharpen
        denoise = settings.denoise
        splitX = placement.destination.x + placement.destination.width / 2
        compareMode = compare.rawValue
        self.rotation = rotation
    }
}

public enum ResumePolicy {
    /// Where to start a video again: not for barely started or nearly finished ones.
    public static func startTime(saved: Double?, duration: Double) -> Double {
        guard let saved, duration > 0, saved > 5, saved < duration * 0.95 else { return 0 }
        return saved
    }
}
