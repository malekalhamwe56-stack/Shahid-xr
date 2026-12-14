import Foundation

public enum AssistantCommand: Equatable, Sendable {
    case openService(String)
    case openAddress(String)
    case openTab(String)          // home, streaming, cinema, enhance, more
    case startCinema
    case enhanceAuto
    case preset(String)
    case adjust(Parameter, Float)
    case screen(Float)            // change of size
    case playPause
    case play
    case pause
    case skip(Double)
    case gamingMode
    case restoreWorkspace
    case upscale
    case subtitles(Bool)
    case translate(String)        // target language code
    case recenter
    case environment(String)

    public enum Parameter: String, Sendable, CaseIterable {
        case sharpness, saturation, brightness, contrast, temperature, noise
    }

    /// Commands that start heavy work or delete something ask first.
    public var needsConfirmation: Bool {
        if case .upscale = self { return true }
        return false
    }
}

/// Understands a fixed set of commands in Arabic and English, without any model.
public enum CommandParser {
    private static func has(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains(TextMatching.normalise($0)) }
    }

    public static func parse(_ input: String) -> AssistantCommand? {
        let text = TextMatching.normalise(input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let opening = has(text, ["open", "launch", "show", "go to", "افتح", "شغل", "اعرض", "روح", "انتقل"])
        let services: [(String, [String])] = [
            ("youtube", ["youtube", "يوتيوب"]), ("netflix", ["netflix", "نتفليكس", "نتفلكس"]),
            ("disney", ["disney", "ديزني"]), ("prime", ["prime", "برايم", "amazon", "امازون"])
        ]
        for (id, words) in services where has(text, words) { return .openService(id) }

        if has(text, ["4k", "upscale", "رفع الدقه", "ارفع الدقه"]) { return .upscale }
        if has(text, ["imax", "ايماكس"]) { return .preset("imax") }
        if has(text, ["night profile", "night mode", "وضع ليلي", "الوضع الليلي"]) { return .preset("night") }
        if has(text, ["black and white", "ابيض واسود"]) { return .preset("mono") }
        if has(text, ["anime", "انمي"]) { return .preset("anime") }
        if has(text, ["natural", "طبيعي", "reset", "اعاده ضبط", "صفر"]) { return .preset("natural") }
        if has(text, ["gaming", "game mode", "وضع الالعاب", "العاب"]) { return .gamingMode }
        if has(text, ["workspace", "مساحه العمل", "مساحات العمل"]) { return .restoreWorkspace }
        if has(text, ["subtitle", "captions", "ترجمه", "الترجمه"]) {
            if has(text, ["off", "stop", "hide", "اوقف", "اخف", "الغ"]) { return .subtitles(false) }
            if has(text, ["arabic", "عربي"]) { return .translate("ar") }
            if has(text, ["english", "انجليزي"]) { return .translate("en") }
            return .subtitles(true)
        }
        if has(text, ["recenter", "re-center", "وسط", "توسيط", "مركز الشاشه"]) { return .recenter }

        let more = has(text, ["increase", "more", "raise", "bigger", "larger", "زد", "زيد", "كبر", "اعلي", "ارفع", "اكثر"])
        let less = has(text, ["decrease", "less", "reduce", "lower", "smaller", "قلل", "صغر", "اقل", "خفض", "خفف"])
        if more || less {
            let sign: Float = less ? -1 : 1
            let parameters: [(AssistantCommand.Parameter, [String])] = [
                (.sharpness, ["sharp", "حده", "وضوح"]), (.saturation, ["saturation", "color", "تشبع", "الالوان"]),
                (.brightness, ["bright", "سطوع", "اضاءه", "الاناره"]), (.contrast, ["contrast", "تباين"]),
                (.temperature, ["warm", "temperature", "دفء", "حراره"]), (.noise, ["noise", "تشويش", "ضوضاء"])
            ]
            for (parameter, words) in parameters where has(text, words) {
                return .adjust(parameter, sign * 0.2)
            }
            if has(text, ["screen", "الشاشه", "شاشه"]) { return .screen(sign * 0.1) }
        }

        if has(text, ["cinema mode", "start cinema", "وضع السينما", "ابدا السينما"]) { return .startCinema }
        if has(text, ["enhance video", "improve", "auto enhance", "حسن", "تحسين تلقائي", "حسن الجوده"]) {
            return .enhanceAuto
        }
        let environments: [(String, [String])] = [
            ("space", ["space", "فضاء"]), ("ocean", ["ocean", "sea", "بحر"]), ("mountain", ["mountain", "جبل"]),
            ("cyberpunk", ["cyberpunk", "سايبربانك"]), ("luxury", ["luxury", "فاخر"])
        ]
        for (id, words) in environments where has(text, words) { return .environment(id) }

        if has(text, ["forward", "skip", "قدم"]) { return .skip(10) }
        if has(text, ["rewind", "back 10", "ارجع", "رجع"]) { return .skip(-10) }
        if has(text, ["pause", "stop", "وقف", "اوقف", "ايقاف"]) { return .pause }
        if text == "play" || has(text, ["resume", "continue", "كمل", "تابع", "شغل الفيديو"]) { return .play }

        if opening {
            if has(text, ["enhance", "التحسين"]) { return .openTab("enhance") }
            if has(text, ["cinema", "السينما", "المكتبه"]) { return .openTab("cinema") }
            if has(text, ["streaming", "browser", "البث", "المتصفح"]) { return .openTab("streaming") }
            if has(text, ["home", "الرئيسيه"]) { return .openTab("home") }
            if has(text, ["settings", "الاعدادات"]) { return .openTab("more") }
            let words = text.split(separator: " ")
            if let address = words.last(where: { $0.contains(".") && $0.count > 3 }) {
                return .openAddress(String(address))
            }
        }
        return nil
    }
}
