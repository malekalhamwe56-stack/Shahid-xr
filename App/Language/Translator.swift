import Foundation
import NaturalLanguage
@preconcurrency import Translation

/// Apple's on-device translation. Languages are downloaded once and then work offline.
enum Translator {
    static let languages: [(code: String, english: String, arabic: String)] = [
        ("ar", "Arabic", "العربية"), ("en", "English", "الإنجليزية"), ("fr", "French", "الفرنسية"),
        ("de", "German", "الألمانية"), ("es", "Spanish", "الإسبانية"), ("tr", "Turkish", "التركية"),
        ("nl", "Dutch", "الهولندية"), ("it", "Italian", "الإيطالية"), ("ru", "Russian", "الروسية"),
        ("ja", "Japanese", "اليابانية"), ("ko", "Korean", "الكورية"), ("zh", "Chinese", "الصينية"),
        ("hi", "Hindi", "الهندية"), ("pt", "Portuguese", "البرتغالية")
    ]

    static func name(_ code: String, arabic: Bool) -> String {
        guard let entry = languages.first(where: { code.hasPrefix($0.code) }) else { return code }
        return arabic ? entry.arabic : entry.english
    }

    static func detect(_ texts: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(texts.prefix(60).joined(separator: " "))
        return recognizer.dominantLanguage?.rawValue
    }

    static func isInstalled(from: String, to: String) async -> Bool {
        let status = await LanguageAvailability().status(from: Locale.Language(identifier: from),
                                                         to: Locale.Language(identifier: to))
        return status == .installed
    }

    /// Throws when the languages are not downloaded yet.
    static func translate(_ texts: [String], from: String, to: String) async throws -> [String] {
        guard !texts.isEmpty, from != to else { return texts }
        let session = TranslationSession(installedSource: Locale.Language(identifier: from),
                                         target: Locale.Language(identifier: to))
        var result = texts
        var start = 0
        while start < texts.count {
            let end = min(start + 40, texts.count)
            let requests = (start..<end).map {
                TranslationSession.Request(sourceText: texts[$0], clientIdentifier: String($0))
            }
            for response in try await session.translations(from: requests) {
                if let id = response.clientIdentifier, let index = Int(id) { result[index] = response.targetText }
            }
            start = end
            try Task.checkCancellation()
        }
        return result
    }
}
