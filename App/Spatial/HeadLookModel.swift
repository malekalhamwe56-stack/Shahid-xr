import CoreMotion
import Observation
import ShahidCore

/// Where the viewer looks in a room or a 360 video. The glasses do their own head tracking and give
/// apps no access to it, so this uses AirPods or the iPhone as the pointer.
@MainActor
@Observable
final class HeadLookModel {
    enum Source: String, CaseIterable, Sendable {
        case drag, airPods, phone
    }

    var source = Source.drag {
        didSet { if source != oldValue { restart() } }
    }
    private(set) var angles = ViewAngles()
    private(set) var unavailable = false

    @ObservationIgnored private let phone = CMMotionManager()
    @ObservationIgnored private let headphones = CMHeadphoneMotionManager()
    @ObservationIgnored private var reference: (yaw: Double, pitch: Double)?
    @ObservationIgnored private var dragged = ViewAngles()
    @ObservationIgnored private var active = false

    func stageChanged(_ mode: StageMode) {
        active = mode != .screen
        recenter()
        restart()
        AppState.shared.spatial.updateSound()
    }

    /// Dragging on the phone turns the view; works with every source.
    func drag(dx: Float, dy: Float) {
        dragged.yaw += dx
        dragged.pitch = min(max(dragged.pitch + dy, -1.3), 1.3)
        if source == .drag || unavailable { angles = dragged }
    }

    func recenter() {
        reference = nil
        dragged = ViewAngles()
        angles = ViewAngles()
    }

    private func restart() {
        phone.stopDeviceMotionUpdates()
        headphones.stopDeviceMotionUpdates()
        unavailable = false
        reference = nil
        guard active else { return }
        switch source {
        case .drag:
            angles = dragged
        case .phone:
            guard phone.isDeviceMotionAvailable else {
                unavailable = true
                return
            }
            phone.deviceMotionUpdateInterval = 1 / 90
            phone.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let attitude = motion?.attitude else { return }
                let yaw = attitude.yaw, pitch = attitude.pitch
                MainActor.assumeIsolated { self?.update(yaw: yaw, pitch: pitch) }
            }
        case .airPods:
            guard headphones.isDeviceMotionAvailable else {
                unavailable = true
                return
            }
            headphones.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let attitude = motion?.attitude else { return }
                let yaw = attitude.yaw, pitch = attitude.pitch
                MainActor.assumeIsolated { self?.update(yaw: yaw, pitch: pitch) }
            }
        }
    }

    private func update(yaw: Double, pitch: Double) {
        if reference == nil { reference = (yaw, pitch) }
        guard let reference else { return }
        var turn = yaw - reference.yaw
        if turn > .pi { turn -= 2 * .pi }
        if turn < -.pi { turn += 2 * .pi }
        angles = ViewAngles(yaw: Float(turn) + dragged.yaw,
                            pitch: min(max(Float(pitch - reference.pitch) + dragged.pitch, -1.4), 1.4))
    }
}
