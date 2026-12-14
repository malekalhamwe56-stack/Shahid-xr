#if canImport(Vision)
import CoreVideo
import XCTest
@testable import ShahidCore

final class MotionTests: XCTestCase {
    /// A textured picture with one bright square at (x, y), counted from the top left.
    private func picture(x: Int, y: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
        let result = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(result, [])
        defer { CVPixelBufferUnlockBaseAddress(result, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(result)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(result)
        for py in 0..<180 {
            for px in 0..<320 {
                let u = px - x, v = py - y
                var value = 40 + ((u &* 7 &+ v &* 13) & 31)
                if u >= 0, u < 60, v >= 0, v < 40 { value = 220 }
                if (u - 100) * (u - 100) + (v - 60) * (v - 60) < 600 { value = 160 }
                for channel in 0..<3 { base[py * row + px * 4 + channel] = UInt8(value) }
                base[py * row + px * 4 + 3] = 255
            }
        }
        return result
    }

    func testDirectionOfMovement() throws {
        let first = try picture(x: 80, y: 60)
        let second = try picture(x: 96, y: 51)   // 16 right, 9 up
        guard let move = FrameMotion.movement(from: first, to: second) else {
            throw XCTSkip("Image registration is not available on this machine")
        }
        XCTAssertEqual(move.x, 16.0 / 320, accuracy: 0.012)
        XCTAssertEqual(move.y, -9.0 / 180, accuracy: 0.015)
    }
}
#endif
