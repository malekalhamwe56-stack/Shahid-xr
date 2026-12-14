@preconcurrency import AVFoundation
import Observation
import ShahidCore
import Speech

enum SpeechError: Error {
    case unsupportedLanguage
    case noAudio
    case noPermission
}

/// Apple's on-device speech recognition. Arabic uses the dictation model.
enum SpeechService {
    static let locales = ["en-US", "en-GB", "ar-SA", "fr-FR", "de-DE", "es-ES", "it-IT", "tr-TR", "nl-NL",
                          "ru-RU", "ja-JP", "ko-KR", "zh-CN", "pt-BR", "hi-IN"]

    /// A module for the language, with its model downloaded.
    static func module(for identifier: String, live: Bool) async throws -> any SpeechModule {
        let locale = Locale(identifier: identifier)
        let reporting: Bool = live
        let module: any SpeechModule
        if SpeechTranscriber.isAvailable, let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            module = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                       reportingOptions: reporting ? [.volatileResults] : [],
                                       attributeOptions: [.audioTimeRange])
        } else if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            module = DictationTranscriber(locale: supported, contentHints: [], transcriptionOptions: [.punctuation],
                                          reportingOptions: reporting ? [.volatileResults] : [],
                                          attributeOptions: [.audioTimeRange])
        } else {
            throw SpeechError.unsupportedLanguage
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        return module
    }

    struct Piece: Sendable {
        var text: String
        var isFinal: Bool
        var words: [(text: String, start: Double, end: Double)]
        var end: Double
    }

    /// The results of either transcriber in one form.
    static func results(of module: any SpeechModule, handle: @escaping @Sendable (Piece) async -> Void) async throws {
        func piece(_ text: AttributedString, isFinal: Bool, range: CMTimeRange) -> Piece {
            var words: [(text: String, start: Double, end: Double)] = []
            for run in text.runs {
                let part = String(text[run.range].characters)
                if let time = run.audioTimeRange {
                    words.append((part, time.start.seconds, time.end.seconds))
                } else if !words.isEmpty {
                    words[words.count - 1].text += part
                }
            }
            return Piece(text: String(text.characters), isFinal: isFinal, words: words, end: range.end.seconds)
        }
        if let transcriber = module as? SpeechTranscriber {
            for try await result in transcriber.results {
                await handle(piece(result.text, isFinal: result.isFinal, range: result.range))
            }
        } else if let transcriber = module as? DictationTranscriber {
            for try await result in transcriber.results {
                await handle(piece(result.text, isFinal: result.isFinal, range: result.range))
            }
        }
    }

    /// Writes the sound of a video to a file the recogniser can read.
    static func audioFile(of video: URL) async throws -> URL {
        let asset = AVURLAsset(url: video)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A)
        else { throw SpeechError.noAudio }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        try await session.export(to: url, as: .m4a)
        return url
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var words: [(text: String, start: Double, end: Double)] = []

        func add(_ new: [(text: String, start: Double, end: Double)]) {
            lock.lock()
            defer { lock.unlock() }
            words.append(contentsOf: new)
        }

        var all: [(text: String, start: Double, end: Double)] {
            lock.lock()
            defer { lock.unlock() }
            return words
        }
    }

    /// Subtitles for a whole video.
    static func transcribe(video: URL, language: String,
                           progress: @escaping @Sendable (Double) async -> Void) async throws -> [Cue] {
        let audio = try await audioFile(of: video)
        defer { try? FileManager.default.removeItem(at: audio) }
        let file = try AVAudioFile(forReading: audio)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        let module = try await module(for: language, live: false)
        let analyzer = SpeechAnalyzer(modules: [module])
        let collector = Collector()
        let reading = Task {
            try await results(of: module) { piece in
                guard piece.isFinal else { return }
                collector.add(piece.words)
                if duration > 0 { await progress(min(piece.end / duration, 1)) }
            }
        }
        do {
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            try await reading.value
        } catch {
            reading.cancel()
            throw error
        }
        return Subtitles.group(words: collector.all)
    }
}

/// Recognises speech from the microphone while it is being spoken.
@MainActor
@Observable
final class LiveSpeech {
    private(set) var listening = false
    private(set) var partial = ""

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var input: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var reading: Task<Void, Never>?

    func start(language: String, onSentence: @escaping @MainActor (String) -> Void) async throws {
        stop()
        guard await AVAudioApplication.requestRecordPermission() else { throw SpeechError.noPermission }
        let module = try await SpeechService.module(for: language, live: true)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw SpeechError.unsupportedLanguage
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.duckOthers, .allowBluetoothHFP,
                                                                              .allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let engine = AVAudioEngine()
        Self.tap(engine, to: format, continuation: continuation)
        try engine.start()

        let analyzer = SpeechAnalyzer(modules: [module])
        self.engine = engine
        self.input = continuation
        self.analyzer = analyzer
        listening = true
        reading = Task { [weak self] in
            try? await SpeechService.results(of: module) { piece in
                await MainActor.run {
                    if piece.isFinal {
                        self?.partial = ""
                        let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty { onSentence(text) }
                    } else {
                        self?.partial = piece.text
                    }
                }
            }
        }
        try await analyzer.start(inputSequence: stream)
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        input?.finish()
        input = nil
        let finishing = analyzer
        analyzer = nil
        if let finishing {
            Task { try? await finishing.finalizeAndFinishThroughEndOfInput() }
        }
        if listening {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        }
        listening = false
        partial = ""
    }

    /// Built outside any actor: the block runs on the audio thread.
    private nonisolated static func tap(_ engine: AVAudioEngine, to format: AVAudioFormat,
                                        continuation: AsyncStream<AnalyzerInput>.Continuation) {
        let source = engine.inputNode.outputFormat(forBus: 0)
        let converter = AVAudioConverter(from: source, to: format)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            guard let converter else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / source.sampleRate) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var given = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if given {
                    status.pointee = .noDataNow
                    return nil
                }
                given = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, output.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: output)) }
        }
    }
}
