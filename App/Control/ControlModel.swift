import AVFoundation
import GameController
import MediaPlayer
import Observation
import ShahidCore

/// Game controllers, keyboards, AirPods and lock-screen buttons, and hand gestures.
@MainActor
@Observable
final class ControlModel {
    private(set) var controllerName: String?
    private(set) var toast: String?
    var gesturesEnabled = false {
        didSet {
            guard gesturesEnabled != oldValue else { return }
            if gesturesEnabled { startGestures() } else { gestures.stop() }
        }
    }
    private(set) var cameraDenied = false

    @ObservationIgnored private let gestures = HandGestures()
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    /// Called once at launch.
    func start() {
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.controllersChanged() }
            }
        }
        _ = NotificationCenter.default.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.keyboardConnected() }
        }
        controllersChanged()
        keyboardConnected()
        remoteCommands()
    }

    func show(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { toast = nil }
        }
    }

    private enum Action {
        case playPause, back, forward, bigger, smaller, compare, room, recenter, snapshot
    }

    private func perform(_ action: Action) {
        let app = AppState.shared
        switch action {
        case .playPause:
            guard app.player.current != nil else { return }
            app.player.togglePlay()
            show(app.player.isPlaying ? "▶︎" : "❚❚")
        case .back:
            app.player.skip(by: -10)
            show("⏪ 10")
        case .forward:
            app.player.skip(by: 10)
            show("10 ⏩")
        case .bigger:
            app.player.setup.size = min(app.player.setup.size + 0.05, 1)
            show("\(Int(app.player.setup.size * 100))%")
        case .smaller:
            app.player.setup.size = max(app.player.setup.size - 0.05, 0.3)
            show("\(Int(app.player.setup.size * 100))%")
        case .compare:
            app.enhance.compare = app.enhance.compare == .enhanced ? .original : .enhanced
            show(app.enhance.compare == .original ? "Original" : "Enhanced")
        case .room:
            app.player.stageMode = app.player.stageMode == .screen ? .room : .screen
        case .recenter:
            app.headLook.recenter()
            show("◎")
        case .snapshot:
            if app.memories.snapshot() { show("📸") }
        }
    }

    private func controllersChanged() {
        let controller = GCController.controllers().first
        controllerName = controller?.vendorName
        guard let pad = controller?.extendedGamepad else { return }
        let map: [(GCControllerButtonInput, Action)] = [
            (pad.buttonA, .playPause), (pad.buttonB, .recenter), (pad.buttonX, .compare), (pad.buttonY, .room),
            (pad.dpad.left, .back), (pad.dpad.right, .forward), (pad.dpad.up, .bigger), (pad.dpad.down, .smaller),
            (pad.rightShoulder, .snapshot)
        ]
        for (button, action) in map {
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.perform(action) }
            }
        }
        pad.rightThumbstick.valueChangedHandler = { _, x, y in
            Task { @MainActor in AppState.shared.headLook.drag(dx: -x * 0.04, dy: y * 0.03) }
        }
    }

    private func keyboardConnected() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, key, pressed in
            guard pressed else { return }
            let action: Action? = switch key {
            case .spacebar: .playPause
            case .leftArrow: .back
            case .rightArrow: .forward
            case .upArrow: .bigger
            case .downArrow: .smaller
            case .keyC: .compare
            case .keyR: .recenter
            case .keyV: .room
            case .keyS: .snapshot
            default: nil
            }
            // Do not steal keys while the user is typing on a web page or in a field.
            guard let action else { return }
            Task { @MainActor in
                if AppState.shared.tab == .cinema || AppState.shared.tab == .enhance { self?.perform(action) }
            }
        }
    }

    private func remoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: Action) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in self?.perform(action) }
                return .success
            }
        }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        add(center.togglePlayPauseCommand, .playPause)
        add(center.playCommand, .playPause)
        add(center.pauseCommand, .playPause)
        add(center.skipForwardCommand, .forward)
        add(center.skipBackwardCommand, .back)
    }

    /// Keeps the lock screen and AirPods controls in step with playback.
    func nowPlayingChanged() {
        let app = AppState.shared
        guard let video = app.player.current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: video.name,
            MPMediaItemPropertyPlaybackDuration: app.player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: app.player.position,
            MPNowPlayingInfoPropertyPlaybackRate: app.player.isPlaying ? 1.0 : 0.0
        ]
    }

    private func startGestures() {
        cameraDenied = false
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                cameraDenied = true
                gesturesEnabled = false
                return
            }
            gestures.start { gesture in
                Task { @MainActor in
                    let control = AppState.shared.control
                    switch gesture {
                    case .openPalm: control.perform(.playPause)
                    case .swipeLeft: control.perform(.back)
                    case .swipeRight: control.perform(.forward)
                    case .swipeUp: control.perform(.bigger)
                    case .swipeDown: control.perform(.smaller)
                    case .victory: control.perform(.snapshot)
                    }
                }
            }
        }
    }
}
