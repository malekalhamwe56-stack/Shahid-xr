#if canImport(Metal)
import Foundation
import Metal
import XCTest
@testable import ShahidCore

/// Compiles the app's real shader and checks pixels on the machine's GPU.
final class ShaderTests: XCTestCase {
    private let width = 32
    private let height = 16

    private struct GPU {
        let device: any MTLDevice
        let queue: any MTLCommandQueue
        let pipeline: any MTLRenderPipelineState
    }

    private func makeGPU() throws -> GPU {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device on this machine")
        }
        // Core/Tests/ShahidCoreTests/ShaderTests.swift -> project root
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent("App/Engine/VideoShader.metal"),
                                encoding: .utf8)
        let library = try device.makeLibrary(source: source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "video_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "video_fragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        return GPU(device: device, queue: queue,
                   pipeline: try device.makeRenderPipelineState(descriptor: descriptor))
    }

    private func texture(_ gpu: GPU, usage: MTLTextureUsage) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = usage
        descriptor.storageMode = .shared
        return try XCTUnwrap(gpu.device.makeTexture(descriptor: descriptor))
    }

    /// Returns BGRA bytes of a render. `level` gives the grey value of each source pixel.
    private func render(_ settings: ColorSettings = .neutral,
                        compare: CompareMode = .enhanced,
                        destination: PixelRect? = nil,
                        level: (Int, Int) -> UInt8) throws -> [UInt8] {
        let gpu = try makeGPU()
        var input = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                for channel in 0..<3 { input[index + channel] = level(x, y) }
            }
        }
        let source = try texture(gpu, usage: .shaderRead)
        let target = try texture(gpu, usage: [.renderTarget, .shaderRead])
        let region = MTLRegionMake2D(0, 0, width, height)
        input.withUnsafeBytes {
            source.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width * 4)
        }

        let full = PixelRect(x: 0, y: 0, width: Float(width), height: Float(height))
        var uniforms = VideoUniforms(
            settings: settings,
            placement: Placement(destination: destination ?? full,
                                 source: PixelRect(x: 0, y: 0, width: 1, height: 1)),
            compare: compare, rotation: 0)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let buffer = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(buffer.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(gpu.pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VideoUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertNil(buffer.error)

        var output = [UInt8](repeating: 0, count: input.count)
        output.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4, from: region, mipmapLevel: 0)
        }
        return output
    }

    private func value(_ bytes: [UInt8], _ x: Int, _ y: Int, channel: Int = 1) -> Int {
        Int(bytes[(y * width + x) * 4 + channel])
    }

    func testNeutralSettingsChangeNothing() throws {
        let out = try render { x, _ in UInt8(x * 8) }
        for x in 0..<width { XCTAssertEqual(value(out, x, 8), x * 8, accuracy: 1) }
    }

    func testExposureAndContrast() throws {
        var settings = ColorSettings()
        settings.exposure = 0.5
        XCTAssertGreaterThan(value(try render(settings) { _, _ in 100 }, 5, 5), 110)
        settings = ColorSettings()
        settings.contrast = 0.5
        XCTAssertLessThan(value(try render(settings) { _, _ in 60 }, 5, 5), 50)
    }

    func testOriginalAndSplit() throws {
        var settings = ColorSettings()
        settings.brightness = 1
        XCTAssertEqual(value(try render(settings, compare: .original) { _, _ in 100 }, 5, 5), 100, accuracy: 1)
        let split = try render(settings, compare: .split) { _, _ in 100 }
        XCTAssertEqual(value(split, 5, 5), 100, accuracy: 1)
        XCTAssertGreaterThan(value(split, 27, 5), 150)
    }

    func testOutsideThePictureIsBlack() throws {
        let out = try render(destination: PixelRect(x: 8, y: 4, width: 16, height: 8)) { _, _ in 200 }
        XCTAssertEqual(value(out, 2, 2), 0)
        XCTAssertEqual(value(out, 16, 8), 200, accuracy: 1)
    }

    func testRedAlignmentMovesOnlyRed() throws {
        var settings = ColorSettings()
        settings.redX = 2
        let out = try render(settings) { x, _ in x == 10 ? 255 : 0 }
        XCTAssertEqual(value(out, 12, 8, channel: 2), 255, accuracy: 1)
        XCTAssertEqual(value(out, 10, 8, channel: 1), 255, accuracy: 1)
        XCTAssertEqual(value(out, 10, 8, channel: 2), 0, accuracy: 1)
    }

    func testSharpenNeverOvershoots() throws {
        var settings = ColorSettings()
        settings.sharpen = 1
        let out = try render(settings) { x, _ in x < 16 ? 60 : 180 }
        for x in 0..<width {
            XCTAssertGreaterThanOrEqual(value(out, x, 8), 59)
            XCTAssertLessThanOrEqual(value(out, x, 8), 181)
        }
    }
}
#endif
