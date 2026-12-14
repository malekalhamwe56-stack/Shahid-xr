@preconcurrency import AVFoundation
import ShahidCore

/// Reads translated subtitles aloud with a system voice and mixes them into a copy of the video.
/// It does not copy the original actors' voices.
@MainActor
enum Dubber {
    private final class Collector: @unchecked Sendable {
        var buffers: [AVAudioPCMBuffer] = []
        var continuation: CheckedContinuation<Void, Never>?
    }

    private static func speak(_ text: String, voice: AVSpeechSynthesisVoice?, rate: Float,
                              synthesizer: AVSpeechSynthesizer) async -> [AVAudioPCMBuffer] {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = rate
        let collector = Collector()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            collector.continuation = continuation
            write(utterance, with: synthesizer, into: collector)
        }
        return collector.buffers
    }

    private nonisolated static func write(_ utterance: AVSpeechUtterance, with synthesizer: AVSpeechSynthesizer,
                                          into collector: Collector) {
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                collector.continuation?.resume()
                collector.continuation = nil
                return
            }
            collector.buffers.append(pcm)
        }
    }

    private static func voiceTrack(cues: [Cue], language: String, duration: Double,
                                   progress: (Double) -> Void) async throws -> URL {
        let synthesizer = AVSpeechSynthesizer()
        let voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
        var file: AVAudioFile?
        var written: AVAudioFramePosition = 0

        for (index, cue) in cues.enumerated() {
            try Task.checkCancellation()
            let text = cue.translation ?? cue.text
            let next = index + 1 < cues.count ? cues[index + 1].start : duration
            let slot = max(next - cue.start, cue.end - cue.start)
            var rate = AVSpeechUtteranceDefaultSpeechRate
            var buffers = await speak(text, voice: voice, rate: rate, synthesizer: synthesizer)
            guard let format = buffers.first?.format else { continue }
            let length = Double(buffers.reduce(0) { $0 + Int($1.frameLength) }) / format.sampleRate
            if length > slot * 1.1, slot > 0.3 {
                // Speak faster so the line ends before the next one starts.
                rate = min(rate * Float(length / slot), 0.65)
                buffers = await speak(text, voice: voice, rate: rate, synthesizer: synthesizer)
            }
            if file == nil {
                file = try AVAudioFile(forWriting: url, settings: format.settings,
                                       commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            }
            guard let file else { continue }
            let start = AVAudioFramePosition(cue.start * format.sampleRate)
            while written < start {
                let count = AVAudioFrameCount(min(start - written, 16_384))
                guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { break }
                silence.frameLength = count
                let list = UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList)
                for buffer in list { memset(buffer.mData, 0, Int(buffer.mDataByteSize)) }
                try file.write(from: silence)
                written += AVAudioFramePosition(count)
            }
            for buffer in buffers where buffer.format == file.processingFormat {
                try file.write(from: buffer)
                written += AVAudioFramePosition(buffer.frameLength)
            }
            progress(Double(index + 1) / Double(cues.count) * 0.7)
        }
        guard file != nil else { throw SpeechError.unsupportedLanguage }
        return url
    }

    /// Writes a new video with the spoken translation over the quietened original sound.
    static func dub(video: URL, cues: [Cue], language: String, output: URL,
                    progress: (Double) -> Void) async throws {
        let asset = AVURLAsset(url: video)
        let duration = try await asset.load(.duration)
        let voice = try await voiceTrack(cues: cues, language: language, duration: duration.seconds,
                                         progress: progress)
        defer { try? FileManager.default.removeItem(at: voice) }

        let composition = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: duration)
        guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw SpeechError.noAudio }
        try videoTrack.insertTimeRange(range, of: sourceVideo, at: .zero)
        videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)

        let mix = AVMutableAudioMix()
        var parameters: [AVMutableAudioMixInputParameters] = []
        if let original = try await asset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio,
                                                   preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(range, of: original, at: .zero)
            let quiet = AVMutableAudioMixInputParameters(track: track)
            quiet.setVolume(0.15, at: .zero)
            parameters.append(quiet)
        }
        let spoken = AVURLAsset(url: voice)
        if let dubbed = try await spoken.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio,
                                                   preferredTrackID: kCMPersistentTrackID_Invalid) {
            let length = try await spoken.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: min(length, duration)), of: dubbed,
                                      at: .zero)
        }
        mix.inputParameters = parameters
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
        else { throw SpeechError.noAudio }
        session.audioMix = mix
        progress(0.8)
        try? FileManager.default.removeItem(at: output)
        try await session.export(to: output, as: .mp4)
        progress(1)
    }
}
