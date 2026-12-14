import ShahidCore
import SwiftUI
import Translation
import UniformTypeIdentifiers

struct SubtitleView: View {
    let app: AppState
    @State private var importing = false
    @State private var download: TranslationSession.Configuration?
    @State private var dubbing: Double?
    @State private var dubMessage = ""
    @State private var dubTask: Task<Void, Never>?

    var body: some View {
        @Bindable var subtitles = app.subtitles
        List {
            Section(tr("Create from the sound", "استخراج من الصوت")) {
                Picker(tr("Spoken language", "لغة الكلام"), selection: $subtitles.language) {
                    ForEach(SpeechService.locales, id: \.self) { code in
                        Text(verbatim: Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
                Button(tr("Create subtitles", "أنشئ الترجمة"), systemImage: "waveform") { app.subtitles.transcribe() }
                    .disabled(app.subtitles.busy || app.player.current == nil)
                if let progress = app.subtitles.progress {
                    ProgressView(value: progress)
                    Button(tr("Cancel", "إلغاء")) { app.subtitles.cancel() }
                }
                if let message = app.subtitles.message {
                    Text(verbatim: message).font(.footnote).foregroundStyle(.orange)
                }
            }
            Section(tr("From a file or the video", "من ملف أو من الفيديو")) {
                Button(tr("Import .srt or .vtt", "استيراد ملف srt أو vtt"), systemImage: "doc.text") { importing = true }
                if !app.subtitles.tracks.isEmpty {
                    Picker(tr("Built-in track", "المسار المدمج"), selection: Binding(
                        get: { app.subtitles.selectedTrack }, set: { app.subtitles.selectTrack($0) })) {
                        Text(verbatim: tr("Automatic", "تلقائي")).tag(-1)
                        ForEach(app.subtitles.tracks.indices, id: \.self) { index in
                            Text(verbatim: app.subtitles.tracks[index]).tag(index)
                        }
                    }
                }
            }
            Section(tr("Translate on this iPhone", "الترجمة على الآيفون")) {
                Picker(tr("To", "إلى"), selection: $subtitles.target) {
                    ForEach(Translator.languages, id: \.code) { language in
                        Text(verbatim: tr(language.english, language.arabic)).tag(language.code)
                    }
                }
                Button(tr("Download languages", "تنزيل اللغات"), systemImage: "arrow.down.circle") {
                    download = TranslationSession.Configuration(
                        source: Locale.Language(identifier: app.subtitles.detectedSource),
                        target: Locale.Language(identifier: app.subtitles.target))
                }
                Button(tr("Translate subtitles", "ترجم"), systemImage: "character.bubble") { app.subtitles.translate() }
                    .disabled(app.subtitles.cues.isEmpty || app.subtitles.busy)
                Picker(tr("Show", "المعروض"), selection: $subtitles.display) {
                    Text(verbatim: tr("Off", "بدون")).tag(SubtitleDisplay.off)
                    Text(verbatim: tr("Original", "الأصلية")).tag(SubtitleDisplay.original)
                    Text(verbatim: tr("Translation", "المترجمة")).tag(SubtitleDisplay.translation)
                    Text(verbatim: tr("Both", "الاثنتان")).tag(SubtitleDisplay.both)
                }
                Text(verbatim: tr("\(app.subtitles.cues.count) lines", "\(app.subtitles.cues.count) سطراً"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(tr("Look", "المظهر")) {
                LabeledSlider(tr("Size", "الحجم"), value: $subtitles.style.size, range: 0.6...1.8, neutral: 1)
                LabeledSlider(tr("Height from bottom", "الارتفاع عن الأسفل"), value: $subtitles.style.position,
                              range: 0...0.4, neutral: 0.06)
                LabeledSlider(tr("Background", "الخلفية"), value: $subtitles.style.background, range: 0...0.9,
                              neutral: 0.35)
                Toggle(tr("Yellow text", "نص أصفر"), isOn: $subtitles.style.yellow)
                Stepper(tr("Delay: \(String(format: "%.1f", app.subtitles.style.delay)) s",
                           "التأخير: \(String(format: "%.1f", app.subtitles.style.delay)) ث"),
                        value: $subtitles.style.delay, in: -30...30, step: 0.5)
            }
            if !app.subtitles.cues.isEmpty {
                Section(tr("Export", "تصدير")) {
                    export(tr("Original (.srt)", "الأصلية (.srt)"), .original)
                    if app.subtitles.hasTranslation {
                        export(tr("Translation (.srt)", "المترجمة (.srt)"), .translation)
                        export(tr("Both (.srt)", "الاثنتان (.srt)"), .both)
                    }
                }
            }
            Section(tr("Dubbing", "الدبلجة")) {
                Text(verbatim: tr(
                    "A system voice reads the translation into a new copy of the video. It does not imitate the actors.",
                    "يقرأ صوت النظام الترجمة في نسخة جديدة من الفيديو، ولا يقلّد أصوات الممثلين."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button(tr("Make dubbed copy", "أنشئ نسخة مدبلجة"), systemImage: "person.wave.2") { dub() }
                    .disabled(!app.subtitles.hasTranslation || dubbing != nil)
                if let dubbing {
                    ProgressView(value: dubbing)
                    Button(tr("Cancel", "إلغاء")) { dubTask?.cancel() }
                }
                if !dubMessage.isEmpty { Text(verbatim: dubMessage).font(.footnote) }
            }
        }
        .navigationTitle(tr("Subtitles", "الترجمة"))
        .translationTask(download) { @Sendable session in
            try? await session.prepareTranslation()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .plainText]) { result in
            if case .success(let url) = result { app.subtitles.importFile(url) }
        }
    }

    @ViewBuilder
    private func export(_ title: String, _ include: Subtitles.Text_) -> some View {
        if let url = app.subtitles.export(include) {
            ShareLink(item: url) { Label(title, systemImage: "square.and.arrow.up") }
        }
    }

    private func dub() {
        guard let video = app.player.current else { return }
        let cues = app.subtitles.cues, language = app.subtitles.target
        let output = URL.documentsDirectory.appending(path: "\(video.name) - \(language) dub.mp4")
        app.player.pause()
        dubbing = 0
        dubMessage = ""
        dubTask = Task {
            do {
                try await Dubber.dub(video: video.url, cues: cues, language: language, output: output) {
                    dubbing = $0
                }
                app.library.refresh()
                dubMessage = tr("Saved in your videos.", "حُفظت ضمن فيديوهاتك.")
            } catch is CancellationError {
                dubMessage = ""
            } catch {
                dubMessage = tr("Dubbing failed: ", "فشلت الدبلجة: ") + error.localizedDescription
            }
            dubbing = nil
        }
    }
}

struct AudioView: View {
    let app: AppState

    var body: some View {
        @Bindable var audio = app.audio
        List {
            Section(tr("Presets", "إعدادات جاهزة")) {
                ForEach(AudioSettings.presets, id: \.id) { preset in
                    Button(tr(preset.english, preset.arabic)) {
                        var settings = preset.settings
                        settings.spatial = app.audio.settings.spatial
                        app.audio.settings = settings
                    }
                }
            }
            Section(tr("Equaliser", "المعادل")) {
                LabeledSlider(tr("Bass", "الجهير"), value: $audio.settings.bass, range: -12...12)
                LabeledSlider(tr("Middle", "الوسط"), value: $audio.settings.mid, range: -12...12)
                LabeledSlider(tr("Treble", "الحاد"), value: $audio.settings.treble, range: -12...12)
                LabeledSlider(tr("Clear speech", "وضوح الحوار"), value: $audio.settings.dialogue, range: 0...1)
                LabeledSlider(tr("Virtual surround", "محيط افتراضي"), value: $audio.settings.surround, range: 0...1)
                LabeledSlider(tr("Night listening", "الاستماع الليلي"), value: $audio.settings.night, range: 0...1)
            }
            Section(tr("Spatial audio", "الصوت المكاني")) {
                Toggle(tr("Spatial audio on supported headphones", "صوت مكاني على السماعات الداعمة"),
                       isOn: $audio.settings.spatial)
                Text(verbatim: tr("With AirPods, iOS keeps the sound anchored as you move your head.",
                                  "مع AirPods يثبّت iOS اتجاه الصوت عند تحريك رأسك."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text(verbatim: tr("Works on your imported videos, not on streaming services.",
                                  "يعمل على فيديوهاتك المستوردة، لا على خدمات البث."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Sound", "الصوت"))
    }
}
