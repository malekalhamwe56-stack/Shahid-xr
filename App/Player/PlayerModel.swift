import AVFoundation
import Observation
import ShahidCore
import UIKit

/// Playback of the user's own video files.
@MainActor
@Observable
final class PlayerModel {
    private(set) var current: VideoItem?
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    /// Clockwise quarter turns for portrait recordings.
    private(set) var rotation: UInt32 = 0
    /// Frames per second recorded in the file.
    private(set) var frameRate: Float = 0
    var protectedContent = false
    var setup = ScreenSetup()

    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored let frames = VideoFrameSource()
    @ObservationIgnored private var ticks = 0

    init() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        _ = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }
    }

    func open(_ item: VideoItem, profile: VideoProfile?) async {
        let asset = AVURLAsset(url: item.url)
        do {
            // Protected files give no frames to any app's own renderer.
            if try await asset.load(.hasProtectedContent) {
                protectedContent = true
                return
            }
            let length = try await asset.load(.duration).seconds
            var turns: UInt32 = 0
            var rate: Float = 0
            if let track = try await asset.loadTracks(withMediaType: .video).first {
                let transform = try await track.load(.preferredTransform)
                turns = ScreenLayout.quarterTurns(a: transform.a, b: transform.b)
                rate = try await track.load(.nominalFrameRate)
            }
            let playerItem = AVPlayerItem(asset: asset)
            frames.attach(to: playerItem)
            player.replaceCurrentItem(with: playerItem)

            current = item
            duration = length.isFinite ? length : 0
            rotation = turns
            frameRate = rate
            setup = profile?.setup ?? ScreenSetup()
            let start = ResumePolicy.startTime(saved: profile?.position, duration: duration)
            position = start
            if start > 0 { seek(to: start) }

            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            play()
            AppState.shared.library.markPlayed(item)
        } catch {
            AppState.shared.library.importFailed = true
        }
    }

    func play() {
        if duration > 0, position >= duration - 0.5 { seek(to: 0) }
        player.play()
        setPlaying(true)
    }

    func pause() {
        player.pause()
        setPlaying(false)
        AppState.shared.saveVideoProfile()
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to seconds: Double) {
        let target = min(max(seconds, 0), duration)
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(by seconds: Double) { seek(to: position + seconds) }

    func close() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        position = 0
        duration = 0
        setPlaying(false)
    }

    private func setPlaying(_ playing: Bool) {
        isPlaying = playing
        // Locking the phone would cut the picture on the glasses.
        UIApplication.shared.isIdleTimerDisabled = playing
    }

    private func tick(_ seconds: Double) {
        guard current != nil, seconds.isFinite else { return }
        position = seconds
        let playing = player.timeControlStatus != .paused
        if playing != isPlaying { setPlaying(playing) }
        ticks += 1
        if playing, ticks % 20 == 0 { AppState.shared.saveVideoProfile() }
    }
}
