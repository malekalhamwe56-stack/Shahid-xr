import Foundation
import XCTest
@testable import ShahidCore

final class GradeTests: XCTestCase {
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ accuracy: Float = 0.01,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.x, b.x, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(a.y, b.y, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(a.z, b.z, accuracy: accuracy, file: file, line: line)
    }

    func testNeutralIsIdentity() {
        for colour in [SIMD3<Float>(0, 0, 0), SIMD3(0.2, 0.5, 0.8), SIMD3(1, 1, 1)] {
            close(ColorGrade.apply(colour, .neutral), colour, 0.001)
        }
    }

    func testCurvesAndWheels() {
        var s = ColorSettings()
        s.master = Curve(mid: 0.15)
        close(ColorGrade.apply(SIMD3(repeating: 0.5), s), SIMD3(repeating: 0.65))
        close(ColorGrade.apply(SIMD3(repeating: 0), s), SIMD3(repeating: 0))
        close(ColorGrade.apply(SIMD3(repeating: 1), s), SIMD3(repeating: 1))
        s = ColorSettings()
        s.gain = RGB(0.5, 0, 0)
        let warm = ColorGrade.apply(SIMD3(repeating: 0.5), s)
        XCTAssertGreaterThan(warm.x, warm.y)
    }

    func testHueBandOnlyTouchesItsHue() {
        var s = ColorSettings()
        s.bands[0].saturation = -1   // red
        let red = ColorGrade.apply(SIMD3(0.8, 0.2, 0.2), s)
        XCTAssertEqual(red.x, red.y, accuracy: 0.02)
        close(ColorGrade.apply(SIMD3(0.2, 0.2, 0.8), s), SIMD3(0.2, 0.2, 0.8))
    }

    func testBlackAndWhiteAndBlackLevel() {
        var s = ColorSettings()
        s.saturation = -1
        let grey = ColorGrade.apply(SIMD3(0.9, 0.1, 0.1), s)
        XCTAssertEqual(grey.x, grey.z, accuracy: 0.001)
        s = ColorSettings()
        s.blackLevel = 1
        close(ColorGrade.apply(SIMD3(repeating: 0.05), s), SIMD3(repeating: 0))
    }

    func testCubeParserAndTable() throws {
        var text = "TITLE \"invert\"\nLUT_3D_SIZE 2\n"
        for b in 0..<2 {
            for g in 0..<2 {
                for r in 0..<2 { text += "\(1 - r) \(1 - g) \(1 - b)\n" }
            }
        }
        let cube = try XCTUnwrap(CubeLUT(cube: text))
        close(cube.sample(SIMD3(0.25, 0.5, 1)), SIMD3(0.75, 0.5, 0))
        XCTAssertNil(CubeLUT(cube: "LUT_3D_SIZE 2\n0 0 0"))
        let table = ColorGrade.table(for: .neutral, imported: cube)
        XCTAssertEqual(table.count, 33 * 33 * 33 * 4)
        XCTAssertEqual(table[0], 1, accuracy: 0.001)   // black becomes white
    }
}

final class AnalysisTests: XCTestCase {
    func testStatsAndTags() {
        var previous: [Float] = []
        let dark = [UInt8](repeating: 10, count: 16 * 16 * 4)
        let stats = ImageStats.measure(bgra: dark, width: 16, height: 16, previousLuma: &previous)
        XCTAssertLessThan(stats.meanLuma, 0.1)
        XCTAssertEqual(stats.motion, 0)
        let tags = SceneClassifier.tags(stats: stats, labels: [("outdoor_sky", 0.9)], faces: 1)
        XCTAssertTrue(tags.contains(.dark))
        XCTAssertTrue(tags.contains(.faces))
        let bright = [UInt8](repeating: 200, count: 16 * 16 * 4)
        let next = ImageStats.measure(bgra: bright, width: 16, height: 16, previousLuma: &previous)
        XCTAssertGreaterThan(next.motion, 0.5)
    }

    func testDirectorMovesGradually() {
        var director = AutoDirector()
        var target = ColorSettings()
        target.shadows = 0.4
        director.update(toward: ColorSettings())
        director.update(toward: target)
        XCTAssertEqual(director.current.shadows, 0.1, accuracy: 0.001)
        var user = ColorSettings()
        user.shadows = 0.95
        XCTAssertEqual(AutoDirector.combine(user, director.current).shadows, 1, accuracy: 0.001)
    }

    func testStabilizerStaysInsideMargin() {
        var stabilizer = Stabilizer()
        for i in 0..<200 {
            let shake = SIMD2<Float>(i % 2 == 0 ? 0.01 : -0.01, 0.004)
            let shift = stabilizer.step(movement: shake, strength: 1, margin: 0.05)
            XCTAssertLessThanOrEqual(abs(shift.x), 0.0501)
            XCTAssertLessThanOrEqual(abs(shift.y), 0.0501)
        }
        let offline = Stabilizer.corrections(movements: [[0, 0], [0.02, 0], [-0.02, 0], [0, 0]], radius: 2, margin: 0.1)
        XCTAssertEqual(offline.count, 4)
        XCTAssertLessThan(offline[1].x, 0)
    }
}

final class SubtitleTests: XCTestCase {
    func testParseSrtAndVtt() {
        let srt = "1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hello</i>\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\nمرحباً\r\n"
        let cues = Subtitles.parse(srt)
        XCTAssertEqual(cues.map(\.text), ["Hello", "مرحباً"])
        XCTAssertEqual(cues[0].end, 2.5, accuracy: 0.001)
        let vtt = "WEBVTT\n\n00:01.000 --> 00:02.000 position:50%\nHi"
        XCTAssertEqual(Subtitles.parse(vtt).first?.start, 1)
        XCTAssertEqual(Subtitles.parse(Subtitles.srt(cues)), cues)
    }

    func testLookupAndGrouping() {
        let cues = Subtitles.numbered([Cue(id: 0, start: 1, end: 2, text: "a"), Cue(id: 0, start: 3, end: 4, text: "b")])
        XCTAssertEqual(Subtitles.cue(at: 1.5, in: cues)?.text, "a")
        XCTAssertNil(Subtitles.cue(at: 2.5, in: cues))
        XCTAssertEqual(Subtitles.cue(at: 4.5, in: cues, delay: 1)?.text, "b")
        let grouped = Subtitles.group(words: [("Hi.", 0, 0.4), (" There", 0.5, 0.9), (" friend", 3, 3.4)])
        XCTAssertEqual(grouped.map(\.text), ["Hi.", "There", "friend"])
        XCTAssertEqual(Subtitles.transcript(cues, upTo: 2, maximumCharacters: 100), "a")
    }
}

final class AudioTests: XCTestCase {
    private func energy(_ settings: AudioSettings, frequency: Float) -> Float {
        var chain = AudioChain(sampleRate: 48_000)
        chain.update(settings)
        var left = (0..<4800).map { sinf(2 * .pi * frequency * Float($0) / 48_000) * 0.2 }
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                chain.process(left: l.baseAddress!, right: r.baseAddress!, count: 4800)
            }
        }
        return left[2400...].reduce(0) { $0 + $1 * $1 }
    }

    func testBassBoostRaisesLowNotesMore() {
        let low = energy(AudioSettings(bass: 9), frequency: 60) / energy(AudioSettings(), frequency: 60)
        let high = energy(AudioSettings(bass: 9), frequency: 5000) / energy(AudioSettings(), frequency: 5000)
        XCTAssertGreaterThan(low, high * 2)
    }
}

final class AssistantTests: XCTestCase {
    func testCommandsInBothLanguages() {
        XCTAssertEqual(CommandParser.parse("Open YouTube"), .openService("youtube"))
        XCTAssertEqual(CommandParser.parse("افتح نتفليكس"), .openService("netflix"))
        XCTAssertEqual(CommandParser.parse("Increase sharpness"), .adjust(.sharpness, 0.2))
        XCTAssertEqual(CommandParser.parse("قلل التشبع"), .adjust(.saturation, -0.2))
        XCTAssertEqual(CommandParser.parse("طبق وضع آيماكس"), .preset("imax"))
        XCTAssertEqual(CommandParser.parse("Start 4K cloud processing"), .upscale)
        XCTAssertEqual(CommandParser.parse("كبّر الشاشة"), .screen(0.1))
        XCTAssertEqual(CommandParser.parse("restore previous workspace"), .restoreWorkspace)
        XCTAssertNil(CommandParser.parse("what is the meaning of life"))
    }

    func testEnvironmentPrompt() {
        let space = EnvironmentSpec.fromPrompt("سينما مستقبلية في الفضاء")
        XCTAssertGreaterThan(space.stars, 0.8)
        XCTAssertEqual(EnvironmentSpec.fromPrompt("a luxury cinema overlooking the ocean").waves, 1)
        XCTAssertEqual(EnvironmentSpec.fromPrompt("a cyberpunk gaming room").grid, 1)
    }

    func testMemorySearch() {
        let now = Date()
        let old = Memory(created: now.addingTimeInterval(-86_400), title: "مشهد الفيلم في الصحراء")
        let new = Memory(created: now, title: "Gaming setup", note: "sharpness 0.3")
        XCTAssertEqual(MemorySearch.search("اعرض المشهد الذي حفظته أمس", in: [old, new], now: now), [old])
        XCTAssertEqual(MemorySearch.search("find the note about my gaming setup", in: [old, new], now: now), [new])
    }
}

final class QueueAndSpatialTests: XCTestCase {
    func testQueueOrderRetryAndHeat() {
        var queue = JobQueue()
        queue.jobs = [Job(video: "a", options: .init(), settings: .neutral),
                      Job(video: "b", options: .init(), settings: .neutral, priority: 1)]
        XCTAssertEqual(queue.next(thermal: .nominal)?.video, "b")
        XCTAssertNil(queue.next(thermal: .critical))
        let id = queue.jobs[1].id
        queue.fail(id, message: "x")
        XCTAssertEqual(queue.jobs[1].state, .waiting)
        queue.fail(id, message: "x")
        XCTAssertEqual(queue.jobs[1].state, .failed)
        XCTAssertEqual(JobQueue.remaining(progress: 0.25, elapsed: 10)!, 30, accuracy: 0.001)
    }

    func testPanelsDoNotExceedCapacity() {
        XCTAssertEqual(PanelLayout.sideBySide.rects(count: 5).count, 2)
        XCTAssertEqual(PanelLayout.grid.rects(count: 3).count, 3)
    }

    func testScreenIsInFrontOfTheViewer() {
        let setup = RoomSetup()
        let centre = RoomMesh.screenPoint(u: 0.5, v: 0.5, setup: setup, aspect: 16.0 / 9.0)
        let view = ViewAngles().viewMatrix(eye: RoomMesh.eye)
        let projection = Matrix4.perspective(tanHalfFovY: 0.5, aspect: 16.0 / 9.0, near: 0.1, far: 100)
        let clip = projection * (view * SIMD4(centre.x, centre.y, centre.z, 1))
        XCTAssertGreaterThan(clip.w, 0)
        XCTAssertLessThan(abs(clip.x / clip.w), 0.01)
        XCTAssertLessThan(abs(clip.y / clip.w), 1)
        // Turning left moves the picture to the right.
        let turned = projection * (ViewAngles(yaw: 0.2).viewMatrix(eye: RoomMesh.eye) * SIMD4(centre.x, centre.y, centre.z, 1))
        XCTAssertGreaterThan(turned.x / turned.w, 0.1)
        XCTAssertFalse(RoomMesh.build(setup: setup, aspect: 1.78).isEmpty)
    }
}
