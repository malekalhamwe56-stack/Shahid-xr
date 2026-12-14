import Foundation

public struct Cue: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var start: Double
    public var end: Double
    public var text: String
    public var translation: String?

    public init(id: Int, start: Double, end: Double, text: String, translation: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.translation = translation
    }
}

public enum Subtitles {
    /// Reads SubRip (.srt) and WebVTT (.vtt).
    public static func parse(_ source: String) -> [Cue] {
        let text = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var cues: [Cue] = []
        for block in text.components(separatedBy: "\n\n") {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timing].components(separatedBy: "-->")
            guard parts.count == 2, let start = time(parts[0]),
                  let end = time(parts[1].trimmingCharacters(in: .whitespaces)
                    .components(separatedBy: " ").first ?? ""),
                  end > start else { continue }
            let body = lines[(timing + 1)...].joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>|\\{[^}]*\\}", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { cues.append(Cue(id: 0, start: start, end: end, text: body)) }
        }
        return numbered(cues)
    }

    public static func numbered(_ cues: [Cue]) -> [Cue] {
        cues.sorted { $0.start < $1.start }.enumerated().map { index, cue in
            var cue = cue
            cue.id = index + 1
            return cue
        }
    }

    static func time(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            .split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    static func stamp(_ seconds: Double) -> String {
        let millis = Int((max(seconds, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", millis / 3_600_000, millis / 60_000 % 60,
                      millis / 1000 % 60, millis % 1000)
    }

    public enum Text_: Sendable { case original, translation, both }

    public static func srt(_ cues: [Cue], include: Text_ = .original) -> String {
        cues.enumerated().map { index, cue in
            let body: String
            switch include {
            case .original: body = cue.text
            case .translation: body = cue.translation ?? cue.text
            case .both: body = [cue.text, cue.translation].compactMap { $0 }.joined(separator: "\n")
            }
            return "\(index + 1)\n\(stamp(cue.start)) --> \(stamp(cue.end))\n\(body)\n"
        }.joined(separator: "\n")
    }

    /// The cue shown at a time. `delay` shifts subtitles later when positive.
    public static func cue(at time: Double, in cues: [Cue], delay: Double = 0) -> Cue? {
        let t = time - delay
        var low = 0, high = cues.count - 1
        var found: Cue?
        while low <= high {
            let middle = (low + high) / 2
            if cues[middle].start <= t {
                if cues[middle].end >= t { found = cues[middle] }
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return found
    }

    /// Joins word timings from speech recognition into readable cues.
    public static func group(words: [(text: String, start: Double, end: Double)],
                             maximumCharacters: Int = 80, maximumSeconds: Double = 6) -> [Cue] {
        var cues: [Cue] = []
        var line = ""
        var start = 0.0
        var end = 0.0
        func flush() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { cues.append(Cue(id: 0, start: start, end: max(end, start + 0.5), text: trimmed)) }
            line = ""
        }
        for word in words {
            let pause = !line.isEmpty && word.start - end > 0.8
            if pause || (!line.isEmpty && (line.count + word.text.count > maximumCharacters
                                           || word.end - start > maximumSeconds)) {
                flush()
            }
            if line.isEmpty { start = word.start }
            line += word.text
            end = word.end
            if let last = word.text.trimmingCharacters(in: .whitespaces).last, ".?!؟".contains(last) { flush() }
        }
        flush()
        return numbered(cues)
    }

    /// Text up to a moment, for spoiler-free questions about the story.
    public static func transcript(_ cues: [Cue], upTo time: Double, maximumCharacters: Int) -> String {
        var lines: [String] = []
        var total = 0
        for cue in cues.reversed() where cue.start <= time {
            total += cue.text.count + 1
            if total > maximumCharacters { break }
            lines.append(cue.text)
        }
        return lines.reversed().joined(separator: "\n")
    }
}
