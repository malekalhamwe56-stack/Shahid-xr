import AVFoundation
import Observation
import ShahidCore

enum SubtitleDisplay: String, Codable, CaseIterable, Sendable {
    case off, original, translation, both
}

struct SubtitleStyle: Codable, Sendable, Equatable {
    var size: Float = 1
    /// Distance from the bottom as a fraction of the screen height.
    var position: Float = 0.06
    var yellow = false
    var background: Float = 0.35
    /// Seconds; positive shows subtitles later.
    var delay: Double = 0
}

/// Subtitles of the current video: embedded, imported or recognised on the phone, and their translation.
@MainActor
@Observable
final class SubtitleModel: NSObject, AVPlayerItemLegibleOutputPushDelegate {
    var style: SubtitleStyle { didSet { styleStore.save(style) } }
    var display = SubtitleDisplay.original
    var language = "en-US"
    var target = AppState.isArabic ? "ar" : "en"
    private(set) var cues: [Cue] = []
    private(set) var tracks: [String] = []
    private(set) var selectedTrack = -1
    private(set) var progress: Double?
    private(set) var message: String?

    @ObservationIgnored private var embedded = ""
    @ObservationIgnored private var video: VideoItem?
    @ObservationIgnored private var item: AVPlayerItem?
    @ObservationIgnored private var group: AVMediaSelectionGroup?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let styleStore = JSONStore<SubtitleStyle>(directory: Storage.directory, name: "subtitle-style")

    override init() {
        style = JSONStore<SubtitleStyle>(directory: Storage.directory, name: "subtitle-style").load() ?? SubtitleStyle()
        super.init()
    }

    var hasTranslation: Bool { cues.contains { $0.translation != nil } }
    var busy: Bool { progress != nil }

    private func store(for video: VideoItem) -> JSONStore<[Cue]> {
        JSONStore<[Cue]>(directory: Storage.folder("subtitles"), name: video.id)
    }

    /// Takes over drawing of embedded subtitles, so they appear on the glasses with the same style.
    func attach(to item: AVPlayerItem) {
        self.item = item
        embedded = ""
        let output = AVPlayerItemLegibleOutput()
        output.setDelegate(self, queue: .main)
        output.suppressesPlayerRendering = true
        item.add(output)
    }

    func load(for video: VideoItem) {
        cancel()
        self.video = video
        cues = store(for: video).load() ?? []
        display = cues.contains { $0.translation != nil } ? .translation : .original
        message = nil
        tracks = []
        selectedTrack = -1
        group = nil
        guard let item else { return }
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            self.group = group
            tracks = group.options.map(\.displayName)
        }
    }

    func unload() {
        cancel()
        video = nil
        item = nil
        cues = []
        tracks = []
        embedded = ""
        message = nil
    }

    func selectTrack(_ index: Int) {
        guard let group, let item else { return }
        selectedTrack = index
        embedded = ""
        item.select(index >= 0 && index < group.options.count ? group.options[index] : nil, in: group)
    }

    nonisolated func legibleOutput(_ output: AVPlayerItemLegibleOutput,
                                   didOutputAttributedStrings strings: [NSAttributedString],
                                   nativeSampleBuffers nativeSamples: [Any], forItemTime itemTime: CMTime) {
        let text = strings.map(\.string).joined(separator: "\n")
        MainActor.assumeIsolated { embedded = text }
    }

    /// What to show now: the line, and its translation under it in dual mode.
    func lines(at position: Double) -> [String] {
        guard display != .off else { return [] }
        if let cue = Subtitles.cue(at: position, in: cues, delay: style.delay) {
            switch display {
            case .off: return []
            case .original: return [cue.text]
            case .translation: return [cue.translation ?? cue.text]
            case .both: return [cue.translation, cue.text].compactMap { $0 }
            }
        }
        return cues.isEmpty && !embedded.isEmpty ? [embedded] : []
    }

    func transcriptSoFar(position: Double, limit: Int = 6000) -> String {
        Subtitles.transcript(cues, upTo: position, maximumCharacters: limit)
    }

    func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        // Older Arabic subtitle files are often in Windows Arabic encoding.
        let windowsArabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: windowsArabic)
            ?? String(data: data, encoding: .isoLatin1) ?? ""
        let parsed = Subtitles.parse(text)
        guard !parsed.isEmpty else {
            message = AppState.isArabic ? "الملف لا يحتوي ترجمة مقروءة" : "No subtitles found in that file"
            return
        }
        cues = parsed
        display = .original
        save()
    }

    func transcribe() {
        guard let video, !busy else { return }
        progress = 0
        message = nil
        let language = language
        task = Task {
            do {
                let result = try await SpeechService.transcribe(video: video.url, language: language) { value in
                    await MainActor.run { AppState.shared.subtitles.report(value) }
                }
                guard !Task.isCancelled, self.video == video else { return }
                cues = result
                display = .original
                save()
                if result.isEmpty {
                    message = AppState.isArabic ? "لم يُكتشف أي كلام" : "No speech was found"
                }
            } catch {
                message = describe(error)
            }
            progress = nil
        }
    }

    func report(_ value: Double) {
        if progress != nil { progress = value }
    }

    func translate() {
        guard let video, !cues.isEmpty, !busy else { return }
        progress = 0
        message = nil
        let texts = cues.map(\.text)
        let target = target
        let source = Translator.detect(texts) ?? String(language.prefix(2))
        task = Task {
            do {
                let translated = try await Translator.translate(texts, from: source, to: target)
                guard !Task.isCancelled, self.video == video, translated.count == cues.count else { return }
                for index in cues.indices { cues[index].translation = translated[index] }
                display = .translation
                save()
            } catch {
                message = AppState.isArabic
                    ? "نزّل لغتي الترجمة أولاً بزر «تنزيل اللغات»"
                    : "Download the two languages first with “Download languages”"
            }
            progress = nil
        }
    }

    /// The language the cues are written in, for downloads.
    var detectedSource: String { Translator.detect(cues.map(\.text)) ?? String(language.prefix(2)) }

    func cancel() {
        task?.cancel()
        task = nil
        progress = nil
    }

    func export(_ include: Subtitles.Text_) -> URL? {
        guard let video, !cues.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appending(path: video.name + ".srt")
        do {
            try Subtitles.srt(cues, include: include).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private func describe(_ error: any Error) -> String {
        switch error {
        case SpeechError.unsupportedLanguage:
            AppState.isArabic ? "هذه اللغة غير متاحة على هذا الجهاز" : "This language is not available on this device"
        case SpeechError.noAudio:
            AppState.isArabic ? "الفيديو بلا صوت" : "The video has no sound"
        default:
            error.localizedDescription
        }
    }

    private func save() {
        guard let video else { return }
        store(for: video).save(cues)
    }
}
