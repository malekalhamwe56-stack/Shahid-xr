import AVFoundation
import MediaToolbox
import Observation
import ShahidCore

/// Settings read by the audio thread.
final class AudioSettingsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = AudioSettings()

    var settings: AudioSettings {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            value = newValue
        }
    }
}

/// State of one audio tap. Touched only by the tap's callbacks.
private final class TapState {
    let box: AudioSettingsBox
    var chain = AudioChain(sampleRate: 48_000)
    var isFloat = false
    var interleaved = false
    var channels = 0

    init(box: AudioSettingsBox) { self.box = box }
}

/// The equaliser, dialogue boost, night mode and virtual surround of the user's own videos.
@MainActor
@Observable
final class AudioModel {
    var settings: AudioSettings {
        didSet {
            box.settings = settings
            store.save(settings)
            if settings.spatial != oldValue.spatial {
                applySpatial(to: AppState.shared.player.player.currentItem)
            }
        }
    }

    @ObservationIgnored private let box = AudioSettingsBox()
    @ObservationIgnored private let store = JSONStore<AudioSettings>(directory: Storage.directory, name: "audio")

    init() {
        settings = JSONStore<AudioSettings>(directory: Storage.directory, name: "audio").load() ?? AudioSettings()
        box.settings = settings
    }

    func attach(to item: AVPlayerItem, asset: AVURLAsset) async {
        applySpatial(to: item)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return }
        item.audioMix = Self.mix(for: track, box: box)
    }

    /// Head-tracked spatial audio is rendered by iOS on AirPods and Beats that support it.
    private func applySpatial(to item: AVPlayerItem?) {
        item?.allowedAudioSpatializationFormats = settings.spatial ? .monoStereoAndMultichannel : []
    }

    private static func mix(for track: AVAssetTrack, box: AudioSettingsBox) -> AVAudioMix? {
        let state = Unmanaged.passRetained(TapState(box: box))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: state.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let flags = format.pointee.mFormatFlags
                state.isFloat = flags & kAudioFormatFlagIsFloat != 0 && format.pointee.mBitsPerChannel == 32
                state.interleaved = flags & kAudioFormatFlagIsNonInterleaved == 0
                state.channels = Int(format.pointee.mChannelsPerFrame)
                state.chain = AudioChain(sampleRate: Float(format.pointee.mSampleRate))
            },
            unprepare: { _ in },
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut) == noErr
                else { return }
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                guard state.isFloat, state.channels > 0 else { return }
                state.chain.update(state.box.settings)
                let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
                let count = Int(framesOut.pointee)
                if state.interleaved {
                    guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
                    let right = state.channels > 1 ? data + 1 : nil
                    state.chain.process(left: data, right: right, count: count, stride: state.channels)
                } else {
                    guard let left = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
                    let right = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
                    state.chain.process(left: left, right: right, count: count)
                }
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else {
            state.release()
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
