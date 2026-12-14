import Foundation
import XCTest
@testable import ShahidCore

final class BrowserTests: XCTestCase {
    func testAddressInput() {
        XCTAssertEqual(AddressInput.url(from: "youtube.com")?.absoluteString, "https://youtube.com")
        XCTAssertEqual(AddressInput.url(from: " https://a.example/x ")?.absoluteString, "https://a.example/x")
        XCTAssertEqual(AddressInput.url(from: "cat videos")?.host, "duckduckgo.com")
        XCTAssertEqual(AddressInput.url(from: "version 2.5")?.host, "duckduckgo.com")
        XCTAssertEqual(AddressInput.url(from: "javascript:alert(1)")?.host, "duckduckgo.com")
        XCTAssertNil(AddressInput.url(from: "   "))
    }

    func testClosingSelectsNeighbour() {
        var session = BrowserSession()
        let a = TabState(), b = TabState(), c = TabState()
        session.open(a)
        session.open(b)
        session.open(c)
        session.select(b.id)
        session.close(b.id)
        XCTAssertEqual(session.selectedID, c.id)
        session.close(c.id)
        XCTAssertEqual(session.selectedID, a.id)
        session.close(a.id)
        XCTAssertNil(session.selectedID)
    }

    func testTabLimitEvictsOldestUnselected() {
        var session = BrowserSession()
        let first = TabState()
        session.open(first)
        for _ in 1..<BrowserSession.maximumTabs { session.open(TabState()) }
        XCTAssertEqual(session.open(TabState()), first.id)
        XCTAssertEqual(session.tabs.count, BrowserSession.maximumTabs)
    }

    func testHistoryDeduplicatesAndSkipsOtherSchemes() {
        var history = History()
        let url = URL(string: "https://example.com/")!
        history.record(url, title: "One")
        history.record(URL(string: "https://example.org/")!, title: "Two")
        history.record(url, title: "")
        history.record(URL(string: "about:blank")!, title: "Blank")
        XCTAssertEqual(history.entries.map(\.title), ["One", "Two"])
    }

    func testSessionAndWorkspaceSurviveDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var session = BrowserSession()
        session.open(TabState(url: URL(string: "https://youtube.com"), title: "YT"))
        session.open(TabState())
        let store = JSONStore<BrowserSession>(directory: folder, name: "session")
        XCTAssertTrue(store.save(session))
        XCTAssertEqual(store.load(), session)

        let workspace = Workspace(name: "Evening", tabs: session.tabs)
        XCTAssertEqual(workspace.pages.count, 1)
        XCTAssertEqual(workspace.makeSession().selected?.title, "YT")
    }
}

final class LayoutTests: XCTestCase {
    private func placements(_ video: (Float, Float), _ screen: (Float, Float),
                            _ change: (inout ScreenSetup) -> Void = { _ in }) -> [Placement] {
        var setup = ScreenSetup()
        change(&setup)
        return ScreenLayout.placements(videoWidth: video.0, videoHeight: video.1,
                                       drawableWidth: screen.0, drawableHeight: screen.1, setup: setup)
    }

    func testFitLetterboxes() {
        let result = placements((1920, 1080), (1920, 1200))
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].destination, PixelRect(x: 0, y: 60, width: 1920, height: 1080))
        XCTAssertEqual(result[0].source, PixelRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testSizeAndPosition() {
        let rect = placements((1920, 1080), (1920, 1200)) { $0.size = 0.5; $0.vertical = -1 }[0].destination
        XCTAssertEqual(rect, PixelRect(x: 480, y: 0, width: 960, height: 540))
    }

    func testFillCropsSource() {
        let result = placements((1920, 1080), (1920, 1080)) { $0.aspect = .r21x9; $0.fill = true }[0]
        XCTAssertEqual(result.destination.height, 1920 / (21.0 / 9.0), accuracy: 0.1)
        XCTAssertLessThan(result.source.height, 1)
        XCTAssertEqual(result.source.width, 1)
    }

    func testSideBySideOutputDrawsBothEyes() {
        let flat = placements((1920, 1080), (3840, 1200))
        XCTAssertEqual(flat.count, 2)
        XCTAssertEqual(flat[1].destination.x, 1920)
        XCTAssertEqual(flat[0].source, flat[1].source)

        let stereo = placements((1920, 1080), (3840, 1200)) { $0.layout = .sideBySide }
        XCTAssertEqual(stereo[0].source.x, 0)
        XCTAssertEqual(stereo[1].source.x, 0.5)
        XCTAssertEqual(stereo[0].destination.width, 1920)
        XCTAssertEqual(stereo[0].destination.height, 1080)
    }

    func testQuarterTurns() {
        XCTAssertEqual(ScreenLayout.quarterTurns(a: 1, b: 0), 0)
        XCTAssertEqual(ScreenLayout.quarterTurns(a: 0, b: 1), 1)
        XCTAssertEqual(ScreenLayout.quarterTurns(a: -1, b: 0), 2)
        XCTAssertEqual(ScreenLayout.quarterTurns(a: 0, b: -1), 3)
    }

    func testUniformSizesMatchShaders() {
        XCTAssertEqual(MemoryLayout<PictureUniforms>.stride, 192)
        XCTAssertEqual(MemoryLayout<StageUniforms>.stride, 72)
        XCTAssertEqual(MemoryLayout<OverlayUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SphereUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<SkyUniforms>.stride, 176)
        XCTAssertEqual(MemoryLayout<MeshVertex>.stride, 32)
        XCTAssertEqual(MemoryLayout<MeshUniforms>.stride, 96)
    }
}

final class PolicyTests: XCTestCase {
    func testGovernor() {
        XCTAssertEqual(PerformanceGovernor.state(thermal: .nominal, lowPower: false, memoryPressure: false), .performance)
        XCTAssertEqual(PerformanceGovernor.state(thermal: .serious, lowPower: false, memoryPressure: false), .thermalProtection)
        XCTAssertEqual(PerformanceGovernor.state(thermal: .critical, lowPower: false, memoryPressure: false), .emergency)
        XCTAssertEqual(PerformanceGovernor.state(thermal: .nominal, lowPower: true, memoryPressure: false), .efficiency)
        var settings = ColorSettings()
        settings.denoise = 1
        settings.sharpen = 1
        let hot = PerformanceGovernor.plan(profile: .balanced, state: .thermalProtection)
        XCTAssertFalse(hot.interpolation)
        XCTAssertEqual(PerformanceGovernor.limit(settings, to: hot).denoise, 0)
        XCTAssertEqual(PerformanceGovernor.limit(settings, to: hot).sharpen, 1)
        let emergency = PerformanceGovernor.plan(profile: .maximumQuality, state: .emergency)
        XCTAssertEqual(emergency.maximumFrameRate, 30)
        XCTAssertEqual(PerformanceGovernor.limit(settings, to: emergency).sharpen, 0)
        XCTAssertTrue(PerformanceGovernor.plan(profile: .maximumQuality, state: .performance).superResolution)
    }

    func testPresetKeepsAlignment() {
        var current = ColorSettings()
        current.redX = 1.5
        let result = ColorPreset.find("cinema")!.applied(over: current)
        XCTAssertEqual(result.redX, 1.5)
        XCTAssertNotEqual(result.contrast, 0)
    }

    func testResume() {
        XCTAssertEqual(ResumePolicy.startTime(saved: 3, duration: 100), 0)
        XCTAssertEqual(ResumePolicy.startTime(saved: 50, duration: 100), 50)
        XCTAssertEqual(ResumePolicy.startTime(saved: 99, duration: 100), 0)
    }

    func testPresetIdentifiersAreUnique() {
        XCTAssertEqual(Set(ColorPreset.builtIn.map(\.id)).count, ColorPreset.builtIn.count)
    }

    func testEveryFeatureIsListedOnce() {
        XCTAssertEqual(Feature.all.map(\.id), Array(1...49))
    }
}
