import Foundation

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

public enum ResumePolicy {
    /// Where to start a video again: not for barely started or nearly finished ones.
    public static func startTime(saved: Double?, duration: Double) -> Double {
        guard let saved, duration > 0, saved > 5, saved < duration * 0.95 else { return 0 }
        return saved
    }
}
