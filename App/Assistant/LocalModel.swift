import Foundation
import FoundationModels
import ShahidCore

enum LocalModelError: Error {
    case unavailable
}

/// Apple's on-device language model. It has no Arabic, so Arabic goes through on-device translation.
enum LocalModel {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { true } else { false }
    }

    static func answer(_ question: String, context: String = "", instructions: String) async throws -> String {
        guard isAvailable else { throw LocalModelError.unavailable }
        let session = LanguageModelSession(instructions: instructions)
        let prompt = context.isEmpty ? question : "Context:\n\(context)\n\nQuestion: \(question)"
        return try await session.respond(to: prompt).content
    }

    /// Answers in the question's language, translating around the model for Arabic.
    static func reply(to question: String, context: String = "", instructions: String) async throws -> String {
        let language = Translator.detect([question]) ?? "en"
        guard language == "ar" else {
            return try await answer(question, context: context, instructions: instructions)
        }
        let english = try await Translator.translate([question], from: "ar", to: "en").first ?? question
        var material = context
        if !context.isEmpty, Translator.detect([context]) == "ar" {
            material = try await Translator.translate([String(context.suffix(3000))], from: "ar", to: "en").first
                ?? context
        }
        let result = try await answer(english, context: material, instructions: instructions)
        let lines = result.split(separator: "\n").map(String.init)
        return try await Translator.translate(lines, from: "en", to: "ar").joined(separator: "\n")
    }
}
