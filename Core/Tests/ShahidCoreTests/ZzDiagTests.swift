import CoreGraphics
import CoreVideo
import Vision
import XCTest

final class ZzDiagTests: XCTestCase {
    nonisolated(unsafe) static var kind = 0

    private static func hash(_ a: Int, _ b: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663)
        h ^= h >> 13
        h = h &* 0x5bd1e995
        h ^= h >> 15
        return Int(h & 255)
    }

    private func gray(_ x: Int, _ y: Int, _ px: Int, _ py: Int) -> Int {
        let u = px - x, v = py - y
        switch Self.kind {
        case 0:
            var value = 40 + ((u &* 7 &+ v &* 13) & 31)
            if u >= 0, u < 60, v >= 0, v < 40 { value = 220 }
            if (u - 100) * (u - 100) + (v - 60) * (v - 60) < 600 { value = 160 }
            return value
        case 1:
            return 30 + Self.hash(u >> 3 &+ 1000, v >> 3 &+ 1000) * 3 / 4
        default:
            var value = 60 + (u &+ 200) / 4 + (v &+ 200) / 6 + Self.hash(u >> 2 &+ 500, v >> 2 &+ 500) / 8
            if u >= 0, u < 60, v >= 0, v < 40 { value = 230 }
            if (u - 100) * (u - 100) + (v - 60) * (v - 60) < 600 { value = 20 }
            return min(max(value, 0), 255)
        }
    }

    private func buffer(_ format: OSType, x: Int, y: Int) -> CVPixelBuffer {
        var result: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, 320, 180, format, attributes, &result)
        let pixels = result!
        CVPixelBufferLockBaseAddress(pixels, [])
        let planar = CVPixelBufferIsPlanar(pixels)
        let base = (planar ? CVPixelBufferGetBaseAddressOfPlane(pixels, 0) : CVPixelBufferGetBaseAddress(pixels))!
            .assumingMemoryBound(to: UInt8.self)
        let row = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixels, 0) : CVPixelBufferGetBytesPerRow(pixels)
        for py in 0..<180 {
            for px in 0..<320 {
                let value = UInt8(gray(x, y, px, py))
                if format == kCVPixelFormatType_32BGRA {
                    for channel in 0..<3 { base[py * row + px * 4 + channel] = value }
                    base[py * row + px * 4 + 3] = 255
                } else {
                    base[py * row + px] = value
                }
            }
        }
        if planar, let chroma = CVPixelBufferGetBaseAddressOfPlane(pixels, 1) {
            memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(pixels, 1) * 90)
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return pixels
    }

    private func image(x: Int, y: Int) -> CGImage {
        var bytes = [UInt8]()
        for py in 0..<180 { for px in 0..<320 { bytes.append(UInt8(gray(x, y, px, py))) } }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: 320, height: 180, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 320,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    func testDiagnose() {
        for kind in 0..<3 {
            Self.kind = kind
            for (dx, dy) in [(16, -9), (-5, 7)] {
                let request = VNTranslationalImageRegistrationRequest(targetedCGImage: image(x: 80, y: 60))
                try? VNImageRequestHandler(cgImage: image(x: 80 + dx, y: 60 + dy)).perform([request])
                let t = request.results?.first?.alignmentTransform
                print("DIAG kind \(kind) move \(dx),\(dy): tx \(t?.tx ?? .nan) ty \(t?.ty ?? .nan)")
            }
        }
        Self.kind = 0
        let formats: [(String, OSType)] = [("bgra", kCVPixelFormatType_32BGRA), ("g8", kCVPixelFormatType_OneComponent8),
                                           ("420", kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)]
        for (name, format) in formats {
            let request = VNTranslationalImageRegistrationRequest(
                targetedCVPixelBuffer: buffer(format, x: 80, y: 60))
            do {
                try VNImageRequestHandler(cvPixelBuffer: buffer(format, x: 96, y: 51)).perform([request])
                let t = request.results?.first?.alignmentTransform
                print("DIAG failed-none \(name): \(String(describing: t))")
            } catch {
                print("DIAG failed \(name): \(error)")
            }
        }
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: image(x: 80, y: 60))
        do {
            try VNImageRequestHandler(cgImage: image(x: 96, y: 51)).perform([request])
            print("DIAG failed-none cg: \(String(describing: request.results?.first?.alignmentTransform))")
        } catch {
            print("DIAG failed cg: \(error)")
        }
        if #available(macOS 14.0, *) {
            let cpu = VNTranslationalImageRegistrationRequest(targetedCGImage: image(x: 80, y: 60))
            let devices = (try? cpu.supportedComputeStageDevices) ?? [:]
            for (stage, list) in devices {
                if let device = list.first(where: { if case .cpu = $0 { true } else { false } }) {
                    cpu.setComputeDevice(device, for: stage)
                }
            }
            do {
                try VNImageRequestHandler(cgImage: image(x: 96, y: 51)).perform([cpu])
                print("DIAG failed-none cpu: \(String(describing: cpu.results?.first?.alignmentTransform)) stages \(devices.keys.map(\.rawValue))")
            } catch {
                print("DIAG failed cpu: \(error)")
            }
        }
    }
}
