#if canImport(Vision)
import CoreVideo
import XCTest
@testable import ShahidCore

final class MotionTests: XCTestCase {
    private static func noise(_ a: Int, _ b: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663)
        h ^= h >> 13
        h = h &* 0x5bd1e995
        h ^= h >> 15
        return Int(h & 255)
    }

    /// A gradient with fine non-repeating texture, a bright box and a dark disc at (x, y).
    /// A repeating texture would let the registration lock onto the wrong period.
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
                var value = 60 + (u + 200) / 4 + (v + 200) / 6 + Self.noise(u >> 2 + 500, v >> 2 + 500) / 8
                if u >= 0, u < 60, v >= 0, v < 40 { value = 230 }
                if (u - 100) * (u - 100) + (v - 60) * (v - 60) < 600 { value = 20 }
                let byte = UInt8(min(max(value, 0), 255))
                for channel in 0..<3 { base[py * row + px * 4 + channel] = byte }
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

        let back = try XCTUnwrap(FrameMotion.movement(from: first, to: try picture(x: 75, y: 67)))
        XCTAssertEqual(back.x, -5.0 / 320, accuracy: 0.012)
        XCTAssertEqual(back.y, 7.0 / 180, accuracy: 0.015)
    }
}
#endif
