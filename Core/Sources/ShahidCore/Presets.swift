import Foundation

public struct ColorPreset: Codable, Sendable, Equatable, Identifiable {
    public enum Group: String, Codable, Sendable, CaseIterable {
        case cinema, film, style, custom
    }

    public var id: String
    public var english: String
    public var arabic: String
    public var group: Group
    public var settings: ColorSettings

    public init(id: String, english: String, arabic: String, group: Group = .custom, settings: ColorSettings) {
        self.id = id
        self.english = english
        self.arabic = arabic
        self.group = group
        self.settings = settings
    }

    /// Applies the look but keeps what belongs to the glasses: alignment and lens compensation.
    public func applied(over current: ColorSettings) -> ColorSettings {
        var result = settings
        result.redX = current.redX
        result.redY = current.redY
        result.blueX = current.blueX
        result.blueY = current.blueY
        result.distortion = current.distortion
        result.redScale = current.redScale
        result.blueScale = current.blueScale
        return result
    }

    public static func find(_ id: String) -> ColorPreset? { builtIn.first { $0.id == id } }

    public static let builtIn: [ColorPreset] = cinemaProfiles + filmLooks + cinematicStyles

    private static let cinemaProfiles: [ColorPreset] = [
        preset("natural", "Natural Color", "ألوان طبيعية", .cinema) { _ in },
        preset("imax", "IMAX Experience", "تجربة آيماكس", .cinema) {
            $0.contrast = 0.1; $0.vibrance = 0.15; $0.sharpen = 0.3; $0.localContrast = 0.25; $0.rolloff = 0.2
        },
        preset("cinema", "Cinema Standard", "سينما", .cinema) {
            $0.contrast = 0.08; $0.saturation = -0.04; $0.temperature = 0.08; $0.gamma = 0.96
        },
        preset("oled", "OLED Black", "أسود عميق", .cinema) {
            $0.blackLevel = 0.5; $0.contrast = 0.06; $0.shadows = 0.08; $0.deband = 0.4
        },
        preset("vivid", "Vivid Cinema", "سينما حيوية", .cinema) {
            $0.contrast = 0.12; $0.vibrance = 0.35; $0.saturation = 0.08; $0.sharpen = 0.25
        },
        preset("hdr", "HDR Experience", "تجربة HDR", .cinema) {
            $0.localContrast = 0.45; $0.localShadows = 0.3; $0.highlightProtection = 0.7; $0.vibrance = 0.15
            $0.hdrBoost = 0.5
        },
        preset("anime", "Anime", "أنمي", .cinema) {
            $0.vibrance = 0.3; $0.contrast = 0.06; $0.sharpen = 0.45; $0.denoise = 0.25; $0.deband = 0.6
        },
        preset("gaming", "Gaming", "ألعاب", .cinema) {
            $0.sharpen = 0.35; $0.shadows = 0.25; $0.gamma = 1.08; $0.vibrance = 0.2
        },
        preset("documentary", "Documentary", "وثائقي", .cinema) {
            $0.sharpen = 0.3; $0.texture = 0.3; $0.shadows = 0.1; $0.vibrance = 0.1
        },
        preset("night", "Night Cinema", "سينما ليلية", .cinema) {
            $0.brightness = -0.08; $0.shadows = 0.2; $0.highlights = -0.3; $0.blueReduction = 0.45
        },
        preset("warm", "Warm Cinema", "سينما دافئة", .cinema) { $0.temperature = 0.4; $0.tint = 0.03 }
    ]

    private static let filmLooks: [ColorPreset] = [
        preset("film.gold", "Golden stock (Kodak-inspired)", "فيلم ذهبي (مستوحى من كوداك)", .film) {
            $0.temperature = 0.18; $0.highlightTint = RGB(0.25, 0.12, -0.1); $0.shadowTint = RGB(0.02, 0, -0.08)
            $0.rolloff = 0.5; $0.grain = 0.25; $0.fade = 0.08; $0.contrast = 0.05
        },
        preset("film.green", "Soft greens (Fujifilm-inspired)", "أخضر ناعم (مستوحى من فوجي)", .film) {
            $0.shadowTint = RGB(-0.1, 0.06, 0.04); $0.highlightTint = RGB(0.04, 0.02, -0.02)
            $0.saturation = -0.08; $0.rolloff = 0.4; $0.grain = 0.2
        },
        preset("film.classic", "Classic cinema", "سينما كلاسيكية", .film) {
            $0.contrast = 0.1; $0.saturation = -0.12; $0.rolloff = 0.6; $0.grain = 0.3; $0.vignette = 0.25
        },
        preset("film.vintage", "Vintage film", "فيلم قديم", .film) {
            $0.fade = 0.6; $0.temperature = 0.3; $0.saturation = -0.3; $0.grain = 0.55; $0.grainSize = 0.6
            $0.vignette = 0.45
        },
        preset("film.digital", "Modern digital cinema", "سينما رقمية حديثة", .film) {
            $0.contrast = 0.06; $0.rolloff = 0.35; $0.localContrast = 0.2; $0.sharpen = 0.15
        },
        preset("mono", "Black and white", "أبيض وأسود", .film) { $0.saturation = -1; $0.contrast = 0.15 },
        preset("film.analog", "Analog film", "فيلم تناظري", .film) {
            $0.grain = 0.45; $0.rolloff = 0.45; $0.fade = 0.2; $0.shadowTint = RGB(0.05, 0, 0.05)
        },
        preset("film.warm", "Warm film", "فيلم دافئ", .film) {
            $0.temperature = 0.3; $0.grain = 0.2; $0.rolloff = 0.4
        },
        preset("film.cool", "Cool film", "فيلم بارد", .film) {
            $0.temperature = -0.3; $0.grain = 0.2; $0.rolloff = 0.4; $0.shadowTint = RGB(-0.05, 0, 0.12)
        }
    ]

    private static let cinematicStyles: [ColorPreset] = [
        preset("style.hollywood", "Hollywood cinema", "هوليوود", .style) {
            $0.shadowTint = RGB(-0.2, 0.02, 0.18); $0.highlightTint = RGB(0.2, 0.06, -0.14); $0.contrast = 0.1
        },
        preset("style.noir", "Film noir", "فيلم نوار", .style) {
            $0.saturation = -1; $0.contrast = 0.3; $0.blackLevel = 0.3; $0.vignette = 0.5; $0.grain = 0.3
        },
        preset("style.epic", "Epic cinema", "ملحمي", .style) {
            $0.contrast = 0.18; $0.saturation = -0.1; $0.localContrast = 0.4; $0.shadowTint = RGB(-0.08, 0, 0.1)
        },
        preset("style.scifi", "Sci-Fi cinema", "خيال علمي", .style) {
            $0.shadowTint = RGB(-0.15, 0.05, 0.2); $0.temperature = -0.2; $0.contrast = 0.14; $0.saturation = -0.15
        }
    ]

    private static func preset(_ id: String, _ english: String, _ arabic: String, _ group: Group,
                               _ change: (inout ColorSettings) -> Void) -> ColorPreset {
        var settings = ColorSettings()
        change(&settings)
        return ColorPreset(id: id, english: english, arabic: arabic, group: group, settings: settings)
    }
}
