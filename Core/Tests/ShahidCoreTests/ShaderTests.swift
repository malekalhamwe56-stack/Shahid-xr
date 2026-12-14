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

    private func source(_ name: String) throws -> String {
        // Core/Tests/ShahidCoreTests/ShaderTests.swift -> project root
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent("App/Engine/\(name).metal"), encoding: .utf8)
    }

    private func makeGPU() throws -> GPU {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device on this machine")
        }
        let library = try device.makeLibrary(source: try source("VideoShader"), options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "video_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "picture_fragment")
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

    private func table(_ gpu: GPU, _ settings: ColorSettings) throws -> any MTLTexture {
        let n = ColorGrade.tableSize
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba32Float
        descriptor.width = n
        descriptor.height = n
        descriptor.depth = n
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(gpu.device.makeTexture(descriptor: descriptor))
        ColorGrade.table(for: settings).withUnsafeBytes {
            texture.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: n * 16, bytesPerImage: n * n * 16)
        }
        return texture
    }

    /// Returns BGRA bytes of a render. `level` gives the grey value of each source pixel.
    private func render(_ settings: ColorSettings = .neutral,
                        compare: CompareMode = .enhanced,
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
        let graded = settings.gradeKey != ColorSettings.neutral.gradeKey
        var uniforms = PictureUniforms(settings: settings, width: width, height: height, compare: compare,
                                       rotation: 0, useLUT: graded)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let buffer = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(buffer.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(gpu.pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentTexture(source, index: 1)
        encoder.setFragmentTexture(try table(gpu, settings), index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PictureUniforms>.stride, index: 0)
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

    func testGradeGoesThroughTheTable() throws {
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

    func testEveryStageFunctionCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let library = try device.makeLibrary(source: try source("StageShader"), options: nil)
        for name in ["stage_vertex", "compose_fragment", "overlay_vertex", "overlay_fragment",
                     "sphere_fragment", "sky_fragment", "mesh_vertex", "mesh_fragment"] {
            XCTAssertNotNil(library.makeFunction(name: name), name)
        }
    }
}
#endif
