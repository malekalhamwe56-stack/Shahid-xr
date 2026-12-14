@preconcurrency import AVFoundation
import Vision

/// Watches the front camera for a few clear hand gestures. Nothing is recorded or sent.
final class HandGestures: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Gesture: Sendable {
        case openPalm, swipeLeft, swipeRight, swipeUp, swipeDown, victory
    }

    private let queue = DispatchQueue(label: "com.malekalhamwe.shahidxr.gestures")
    private var session: AVCaptureSession?
    private var handler: (@Sendable (Gesture) -> Void)?
    // Touched on `queue` only.
    private var trail: [(time: Double, point: CGPoint)] = []
    private var held: (gesture: Gesture, since: Double)?
    private var quietUntil = 0.0
    private var frame = 0

    func start(_ handler: @escaping @Sendable (Gesture) -> Void) {
        queue.async { [self] in
            self.handler = handler
            guard session == nil,
                  let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: camera)
            else { return }
            let session = AVCaptureSession()
            session.sessionPreset = .vga640x480
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddInput(input), session.canAddOutput(output) else { return }
            session.addInput(input)
            session.addOutput(output)
            session.startRunning()
            self.session = session
        }
    }

    func stop() {
        queue.async { [self] in
            session?.stopRunning()
            session = nil
            trail = []
            held = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        frame += 1
        // Ten looks a second are enough and save battery.
        guard frame % 3 == 0, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 1
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .leftMirrored).perform([request])
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard let hand = request.results?.first, let points = try? hand.recognizedPoints(.all),
              let wrist = points[.wrist], wrist.confidence > 0.4, time > quietUntil
        else {
            trail = []
            held = nil
            return
        }

        func extended(_ tip: VNHumanHandPoseObservation.JointName,
                      _ middle: VNHumanHandPoseObservation.JointName) -> Bool {
            guard let t = points[tip], let m = points[middle], t.confidence > 0.3, m.confidence > 0.3 else {
                return false
            }
            return hypot(t.location.x - wrist.location.x, t.location.y - wrist.location.y)
                > hypot(m.location.x - wrist.location.x, m.location.y - wrist.location.y) * 1.15
        }
        let index = extended(.indexTip, .indexPIP), middle = extended(.middleTip, .middlePIP)
        let ring = extended(.ringTip, .ringPIP), little = extended(.littleTip, .littlePIP)

        // A moving hand is a swipe.
        trail.append((time, wrist.location))
        trail.removeAll { time - $0.time > 0.5 }
        if let first = trail.first, trail.count > 2 {
            let dx = wrist.location.x - first.point.x, dy = wrist.location.y - first.point.y
            if abs(dx) > 0.28, abs(dx) > abs(dy) * 1.5 {
                fire(dx > 0 ? .swipeRight : .swipeLeft, at: time)
                return
            }
            if abs(dy) > 0.25, abs(dy) > abs(dx) * 1.5 {
                fire(dy > 0 ? .swipeUp : .swipeDown, at: time)
                return
            }
            if hypot(dx, dy) > 0.08 {
                held = nil
                return
            }
        }
        // A still pose held for a moment is a command.
        let pose: Gesture? = index && middle && ring && little ? .openPalm
            : index && middle && !ring && !little ? .victory : nil
        guard let pose else {
            held = nil
            return
        }
        if held?.gesture != pose { held = (pose, time) }
        if let held, time - held.since > 0.8 { fire(pose, at: time) }
    }

    private func fire(_ gesture: Gesture, at time: Double) {
        quietUntil = time + 1.5
        trail = []
        held = nil
        handler?(gesture)
    }
}
