import AVFoundation
import MetalKit
import Observation
import ShahidCore
import UIKit

/// The virtual room: which one, how the viewer sits in it, and its quiet background sound.
@MainActor
@Observable
final class SpatialModel {
    private struct Saved: Codable {
        var environment: String
        var custom: [EnvironmentSpec]
        var room: RoomSetup
        var roomLight: Float
        var ambientGlow: Float
        var ambientVolume: Float
    }

    private(set) var custom: [EnvironmentSpec] = []
    private(set) var selectedID = "imax"
    var room = RoomSetup() { didSet { save() } }
    /// How strongly the film lights the room.
    var roomLight: Float = 0.25 { didSet { save() } }
    /// Soft glow around the flat screen.
    var ambientGlow: Float = 0 { didSet { save() } }
    var ambientVolume: Float = 0 { didSet { save(); updateSound() } }
    /// True while `init` restores saved values: their observers must not reach `AppState.shared`,
    /// which is still being created.
    @ObservationIgnored private var restoring = false

    @ObservationIgnored private(set) var backdrop: (any MTLTexture)?
    @ObservationIgnored private let store = JSONStore<Saved>(directory: Storage.directory, name: "spatial")
    @ObservationIgnored private let sound = AmbientPlayer()

    var environments: [EnvironmentSpec] { EnvironmentSpec.builtIn + custom }
    var environment: EnvironmentSpec { environments.first { $0.id == selectedID } ?? EnvironmentSpec.builtIn[0] }

    init() {
        restoring = true
        defer { restoring = false }
        if let saved = store.load() {
            custom = saved.custom
            selectedID = saved.environment
            room = saved.room
            roomLight = saved.roomLight
            ambientGlow = saved.ambientGlow
            ambientVolume = saved.ambientVolume
        }
        loadBackdrop()
    }

    func select(_ id: String) {
        guard let spec = environments.first(where: { $0.id == id }) else { return }
        selectedID = id
        room = spec.room
        loadBackdrop()
        updateSound()
        save()
    }

    /// Makes a room from a written description, with an optional picture as the horizon.
    func create(from prompt: String, backdrop image: URL?) {
        var spec = EnvironmentSpec.fromPrompt(prompt)
        if let image {
            let name = UUID().uuidString + ".jpg"
            if (try? FileManager.default.copyItem(at: image, to: Storage.folder("backdrops").appending(path: name))) != nil {
                spec.backdrop = name
            }
        }
        custom.removeAll { $0.id == spec.id }
        custom.append(spec)
        select(spec.id)
    }

    func delete(_ spec: EnvironmentSpec) {
        custom.removeAll { $0.id == spec.id }
        if selectedID == spec.id { select("imax") }
        if !spec.backdrop.isEmpty {
            try? FileManager.default.removeItem(at: Storage.folder("backdrops").appending(path: spec.backdrop))
        }
        save()
    }

    func updateSound() {
        guard !restoring else { return }
        let app = AppState.shared
        sound.play(app.player.stageMode == .room ? environment.sound : .none, volume: ambientVolume)
    }

    private func loadBackdrop() {
        backdrop = nil
        let name = environment.backdrop
        guard !name.isEmpty, let core = MetalCore.shared else { return }
        let url = Storage.folder("backdrops").appending(path: name)
        let loader = MTKTextureLoader(device: core.device)
        backdrop = try? loader.newTexture(URL: url, options: [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft])
    }

    private func save() {
        guard !restoring else { return }
        store.save(Saved(environment: selectedID, custom: custom, room: room, roomLight: roomLight,
                         ambientGlow: ambientGlow, ambientVolume: ambientVolume))
    }
}

/// Generates waves, wind or a low hum on the fly, so no audio files are needed.
private final class AmbientPlayer {
    private var engine: AVAudioEngine?
    private var playing = AmbientSound.none

    func play(_ sound: AmbientSound, volume: Float) {
        let wanted = volume > 0 ? sound : .none
        if wanted != playing {
            engine?.stop()
            engine = nil
            playing = wanted
            if wanted != .none { start(wanted) }
        }
        engine?.mainMixerNode.outputVolume = volume * 0.5
    }

    private func start(_ sound: AmbientSound) {
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let source = Self.node(sound, rate: rate, format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            self.engine = engine
        } catch {
            playing = .none
        }
    }

    /// Built outside any actor: the block runs on the audio thread.
    private nonisolated static func node(_ sound: AmbientSound, rate: Double,
                                         format: AVAudioFormat) -> AVAudioSourceNode {
        var low: Float = 0
        var phase: Double = 0
        var time: Double = 0
        var seed: UInt32 = 0x12345
        return AVAudioSourceNode(format: format) { _, _, count, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            for frame in 0..<Int(count) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Float(seed >> 16) / 32_768 - 1
                time += 1 / rate
                var value: Float = 0
                switch sound {
                case .waves:
                    low += (noise - low) * 0.04
                    let swell = Float(0.55 + 0.45 * sin(time * 2 * .pi / 9))
                    value = low * swell * 0.9
                case .wind:
                    let cutoff = Float(0.012 + 0.008 * sin(time * 2 * .pi / 13))
                    low += (noise - low) * cutoff
                    value = low * 1.6
                case .hum:
                    phase += 2 * .pi * 55 / rate
                    low += (noise - low) * 0.008
                    value = Float(sin(phase) * 0.12 + sin(phase * 1.5) * 0.05) + low * 0.5
                case .none:
                    value = 0
                }
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = value
                }
            }
            return noErr
        }
    }
}
