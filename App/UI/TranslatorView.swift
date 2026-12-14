import AVFoundation
import ShahidCore
import SwiftUI
import Translation

/// Listens through the microphone and translates each sentence on the phone.
struct TranslatorView: View {
    private struct Line: Identifiable {
        let id = UUID()
        var original: String
        var translation: String
    }

    @State private var speech = LiveSpeech()
    @State private var lines: [Line] = []
    @State private var from = "en-US"
    @State private var to = "ar"
    @State private var speak = false
    @State private var failure = ""
    @State private var download: TranslationSession.Configuration?
    @State private var voice = AVSpeechSynthesizer()

    var body: some View {
        List {
            Section {
                Picker(tr("They speak", "لغة المتكلم"), selection: $from) {
                    ForEach(SpeechService.locales, id: \.self) { code in
                        Text(verbatim: Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
                Picker(tr("Translate to", "ترجم إلى"), selection: $to) {
                    ForEach(Translator.languages, id: \.code) { language in
                        Text(verbatim: tr(language.english, language.arabic)).tag(language.code)
                    }
                }
                Toggle(tr("Speak the translation", "انطق الترجمة"), isOn: $speak)
                Button(tr("Download languages", "تنزيل اللغات"), systemImage: "arrow.down.circle") {
                    download = TranslationSession.Configuration(
                        source: Locale.Language(identifier: String(from.prefix(2))),
                        target: Locale.Language(identifier: to))
                }
                Button(speech.listening ? tr("Stop", "إيقاف") : tr("Start listening", "ابدأ الاستماع"),
                       systemImage: speech.listening ? "stop.circle" : "mic.circle") { toggle() }
                if !failure.isEmpty { Text(verbatim: failure).font(.footnote).foregroundStyle(.orange) }
                if !speech.partial.isEmpty { Text(verbatim: speech.partial).foregroundStyle(Theme.cyan) }
            }
            Section {
                ForEach(lines.reversed()) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: line.translation).font(.headline)
                        Text(verbatim: line.original).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(tr("Live translator", "المترجم الفوري"))
        .translationTask(download) { @Sendable session in
            try? await session.prepareTranslation()
        }
        .onDisappear { speech.stop() }
    }

    private func toggle() {
        if speech.listening {
            speech.stop()
            return
        }
        failure = ""
        Task {
            do {
                try await speech.start(language: from) { sentence in
                    Task { await translate(sentence) }
                }
            } catch {
                speech.stop()
                failure = tr("Listening could not start. Check the microphone permission and the language.",
                             "تعذّر بدء الاستماع. تأكد من إذن الميكروفون واللغة.")
            }
        }
    }

    private func translate(_ sentence: String) async {
        do {
            let result = try await Translator.translate([sentence], from: String(from.prefix(2)), to: to).first ?? ""
            lines.append(Line(original: sentence, translation: result))
            if lines.count > 100 { lines.removeFirst() }
            if speak {
                let utterance = AVSpeechUtterance(string: result)
                utterance.voice = AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(to) }
                voice.speak(utterance)
            }
        } catch {
            failure = tr("Download the two languages first.", "نزّل اللغتين أولاً.")
        }
    }
}
