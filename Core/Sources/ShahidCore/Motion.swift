#if canImport(Vision)
import CoreVideo
import Vision

public enum FrameMotion {
    /// How far the picture moved from `previous` to `current`, in fractions of the frame,
    /// +x to the right and +y down. Nil when the two cannot be compared.
    public static func movement(from previous: CVPixelBuffer, to current: CVPixelBuffer) -> SIMD2<Float>? {
        let width = CVPixelBufferGetWidth(current), height = CVPixelBufferGetHeight(current)
        guard width > 0, height > 0, width == CVPixelBufferGetWidth(previous),
              height == CVPixelBufferGetHeight(previous) else { return nil }
        let request = VNTranslationalImageRegistrationRequest(targetedCVPixelBuffer: previous)
        do {
            try VNImageRequestHandler(cvPixelBuffer: current).perform([request])
        } catch {
            return nil
        }
        guard let transform = request.results?.first?.alignmentTransform else { return nil }
        // Vision counts y upwards.
        let move = SIMD2(Float(transform.tx) / Float(width), -Float(transform.ty) / Float(height))
        // A very large jump is a scene cut, not camera shake.
        return abs(move.x) < 0.2 && abs(move.y) < 0.2 ? move : nil
    }
}
#endif
