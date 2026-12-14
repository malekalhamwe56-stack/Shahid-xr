import Foundation

public enum AmbientSound: String, Codable, Sendable, CaseIterable {
    case none, waves, wind, hum
}

/// A virtual room around the screen. Rendered in 3D by the sky and mesh shaders.
public struct EnvironmentSpec: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var english: String
    public var arabic: String
    public var top: RGB
    public var horizon: RGB
    public var ground: RGB
    public var accent: RGB
    public var stars: Float = 0
    public var mountains: Float = 0
    public var waves: Float = 0
    public var grid: Float = 0
    public var city: Float = 0
    public var seats = false
    public var room = RoomSetup()
    public var sound = AmbientSound.none
    /// File name of an optional backdrop image in the app's storage.
    public var backdrop = ""

    public init(id: String, english: String, arabic: String, top: RGB, horizon: RGB, ground: RGB, accent: RGB) {
        self.id = id
        self.english = english
        self.arabic = arabic
        self.top = top
        self.horizon = horizon
        self.ground = ground
        self.accent = accent
    }

    private static func make(_ id: String, _ english: String, _ arabic: String, _ top: RGB, _ horizon: RGB,
                             _ ground: RGB, _ accent: RGB,
                             _ change: (inout EnvironmentSpec) -> Void) -> EnvironmentSpec {
        var spec = EnvironmentSpec(id: id, english: english, arabic: arabic, top: top, horizon: horizon,
                                   ground: ground, accent: accent)
        change(&spec)
        return spec
    }

    public static let builtIn: [EnvironmentSpec] = [
        make("imax", "Giant screen theatre", "صالة الشاشة العملاقة",
             RGB(0.004, 0.004, 0.008), RGB(0.02, 0.018, 0.022), RGB(0.012, 0.01, 0.012), RGB(0.4, 0.3, 0.2)) {
            $0.seats = true
            $0.room = RoomSetup(width: 14, distance: 9, curvature: 0.55, reflection: 0.2)
        },
        make("luxury", "Private luxury cinema", "سينما خاصة فاخرة",
             RGB(0.015, 0.006, 0.006), RGB(0.07, 0.025, 0.02), RGB(0.035, 0.015, 0.012), RGB(0.7, 0.5, 0.25)) {
            $0.seats = true
            $0.room = RoomSetup(width: 7, distance: 6, curvature: 0.15, reflection: 0.3)
        },
        make("space", "Space cinema", "سينما الفضاء",
             RGB(0.0, 0.0, 0.015), RGB(0.015, 0.012, 0.05), RGB(0.003, 0.003, 0.01), RGB(0.3, 0.4, 1)) {
            $0.stars = 1
            $0.sound = .hum
            $0.room = RoomSetup(width: 9, distance: 8, curvature: 0.35, showSeats: false, reflection: 0.25)
        },
        make("modern", "Modern cinema", "سينما حديثة",
             RGB(0.012, 0.014, 0.02), RGB(0.05, 0.055, 0.07), RGB(0.02, 0.022, 0.028), RGB(0.35, 0.85, 0.95)) {
            $0.seats = true
            $0.room = RoomSetup(width: 9, distance: 7.5, curvature: 0.25, reflection: 0.45)
        },
        make("black", "Minimal black", "أسود بسيط",
             RGB(0, 0, 0), RGB(0, 0, 0), RGB(0, 0, 0), RGB(0, 0, 0)) {
            $0.room = RoomSetup(width: 8, distance: 6.5, curvature: 0.2, showSeats: false, reflection: 0.12)
        },
        make("ocean", "Ocean view", "إطلالة على البحر",
             RGB(0.02, 0.04, 0.12), RGB(0.22, 0.14, 0.16), RGB(0.005, 0.025, 0.05), RGB(0.9, 0.7, 0.55)) {
            $0.waves = 1
            $0.stars = 0.35
            $0.sound = .waves
            $0.room = RoomSetup(width: 8, distance: 7, curvature: 0.25, height: 0.5, showSeats: false, reflection: 0.3)
        },
        make("mountain", "Mountain cinema", "سينما الجبال",
             RGB(0.03, 0.06, 0.14), RGB(0.16, 0.18, 0.26), RGB(0.01, 0.018, 0.025), RGB(0.5, 0.6, 0.8)) {
            $0.mountains = 1
            $0.stars = 0.5
            $0.sound = .wind
            $0.room = RoomSetup(width: 8, distance: 7, curvature: 0.2, height: 0.6, showSeats: false, reflection: 0.2)
        },
        make("cyberpunk", "Cyberpunk room", "غرفة سايبربانك",
             RGB(0.02, 0.0, 0.05), RGB(0.14, 0.02, 0.16), RGB(0.008, 0.004, 0.02), RGB(0.0, 0.9, 1)) {
            $0.grid = 1
            $0.city = 1
            $0.sound = .hum
            $0.room = RoomSetup(width: 8, distance: 6, curvature: 0.45, showSeats: false, reflection: 0.5)
        },
        make("studio", "Dark studio", "استوديو داكن",
             RGB(0.025, 0.025, 0.028), RGB(0.06, 0.058, 0.056), RGB(0.018, 0.018, 0.018), RGB(0.6, 0.6, 0.6)) {
            $0.room = RoomSetup(width: 6, distance: 5, curvature: 0.1, showSeats: false, reflection: 0.35)
        },
        make("scifi", "Science-fiction deck", "منصة خيال علمي",
             RGB(0.0, 0.008, 0.02), RGB(0.02, 0.08, 0.11), RGB(0.006, 0.012, 0.016), RGB(0.2, 0.7, 1)) {
            $0.stars = 0.8
            $0.grid = 0.7
            $0.sound = .hum
            $0.room = RoomSetup(width: 10, distance: 8, curvature: 0.5, showSeats: false, reflection: 0.55)
        }
    ]

    /// Builds a room from a description in English or Arabic by matching words.
    public static func fromPrompt(_ prompt: String) -> EnvironmentSpec {
        let text = TextMatching.normalise(prompt)
        func has(_ words: [String]) -> Bool { words.contains { text.contains(TextMatching.normalise($0)) } }

        var base = "black"
        if has(["space", "galaxy", "فضاء", "مجرة"]) { base = "space" }
        if has(["ocean", "sea", "beach", "بحر", "محيط", "شاطئ"]) { base = "ocean" }
        if has(["mountain", "forest", "جبل", "جبال", "غابة"]) { base = "mountain" }
        if has(["cyberpunk", "neon", "city", "gaming", "نيون", "مدينة", "ألعاب", "سايبر"]) { base = "cyberpunk" }
        if has(["science", "sci-fi", "futuristic", "مستقبل", "خيال علمي"]) && base == "black" { base = "scifi" }
        if has(["studio", "minimal", "استوديو", "بسيط"]) { base = "studio" }
        if has(["luxury", "private", "فاخر", "خاص"]) && base == "black" { base = "luxury" }
        if has(["imax", "theatre", "theater", "cinema hall", "صالة"]) && base == "black" { base = "imax" }
        if has(["cinema", "سينما"]) && base == "black" { base = "modern" }

        var spec = builtIn.first { $0.id == base } ?? builtIn[0]
        spec.id = "custom-" + String(text.hashValue.magnitude, radix: 36)
        spec.english = prompt
        spec.arabic = prompt
        if has(["star", "night", "نجوم", "ليل"]) { spec.stars = max(spec.stars, 0.9) }
        if has(["mountain", "جبل", "جبال"]) { spec.mountains = 1 }
        if has(["ocean", "sea", "بحر", "محيط"]) { spec.waves = 1 }
        if has(["sunset", "warm", "غروب", "دافئ"]) {
            spec.horizon = RGB(0.35, 0.13, 0.07)
            spec.accent = RGB(1, 0.6, 0.3)
        }
        if has(["sunrise", "dawn", "شروق", "فجر"]) {
            spec.top = RGB(0.08, 0.12, 0.28)
            spec.horizon = RGB(0.4, 0.22, 0.18)
        }
        if has(["red", "أحمر"]) { spec.accent = RGB(1, 0.15, 0.1) }
        if has(["green", "أخضر"]) { spec.accent = RGB(0.2, 1, 0.4) }
        if has(["blue", "أزرق"]) { spec.accent = RGB(0.15, 0.45, 1) }
        if has(["purple", "بنفسجي"]) { spec.accent = RGB(0.65, 0.3, 1) }
        if has(["huge", "giant", "big", "عملاق", "ضخم", "كبير"]) {
            spec.room.width = 14
            spec.room.distance = 9
        }
        if has(["seats", "مقاعد"]) { spec.room.showSeats = true; spec.seats = true }
        return spec
    }
}

public enum TextMatching {
    /// Lower case, no Arabic vowel marks, and one form for alef, yeh and teh marbuta.
    public static func normalise(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.value {
            case 0x064B...0x065F, 0x0670, 0x0640: continue
            case 0x0623, 0x0625, 0x0622: result.unicodeScalars.append("\u{0627}")
            case 0x0649: result.unicodeScalars.append("\u{064A}")
            case 0x0629: result.unicodeScalars.append("\u{0647}")
            case 0x0660...0x0669:
                result += String(scalar.value - 0x0660)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Share of the query's words found in the text, 0...1.
    public static func score(query: String, in text: String) -> Float {
        let words = normalise(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !words.isEmpty else { return 0 }
        let haystack = normalise(text)
        var found: Float = 0
        for word in words {
            // Ignore the Arabic article so "الفيلم" finds "فيلم".
            let stem = word.hasPrefix("ال") && word.count > 3 ? String(word.dropFirst(2)) : word
            if haystack.contains(stem) { found += 1 }
        }
        return found / Float(words.count)
    }
}
