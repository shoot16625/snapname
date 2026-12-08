import XCTest
@testable import SnapnameCore

final class CaptureFilterTests: XCTestCase {
    private let shot = "スクリーンショット 2026-12-08 14.32.10.png"

    func testScreenshotIsProcessed() async throws {
        let d = TempDirectory()
        let d1 = await CaptureFilter(includeScreenRecordings: false).decision(for: d.touch(shot))
        XCTAssertEqual(d1, .process)
    }

    func testMissingSkipped() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent(shot)
        let d2 = await CaptureFilter(includeScreenRecordings: true).decision(for: url)
        XCTAssertEqual(d2, .skip(.missing))
    }

    func testDirectorySkipped() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("スクリーンショット 2026-12-08 14.32.10.png", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let d3 = await CaptureFilter(includeScreenRecordings: true).decision(for: url)
        XCTAssertEqual(d3, .skip(.directory))
    }

    func testMovSkippedWhenRecordingsDisabled() async throws {
        let d = TempDirectory()
        let url = d.touch("画面収録 2026-12-08 14.32.10.mov")
        let d4 = await CaptureFilter(includeScreenRecordings: false).decision(for: url)
        XCTAssertEqual(d4, .skip(.recordingDisabled))
        let d5 = await CaptureFilter(includeScreenRecordings: true).decision(for: url)
        XCTAssertEqual(d5, .process)
    }

    func testNonScreenshotSkipped() async throws {
        let d = TempDirectory()
        let d6 = await CaptureFilter(includeScreenRecordings: true).decision(for: d.touch("notes.png"))
        XCTAssertEqual(d6, .skip(.notScreenCapture))
    }

    func testProcessedSkipped() async throws {
        let d = TempDirectory()
        let url = d.touch(shot)
        try FileTagger.markProcessed(url)
        let d7 = await CaptureFilter(includeScreenRecordings: true).decision(for: url)
        XCTAssertEqual(d7, .skip(.alreadyProcessed))
    }

    func testHiddenSkipped() async throws {
        let d = TempDirectory()
        let url = d.touch("." + shot)
        let d8 = await CaptureFilter(includeScreenRecordings: true).decision(for: url)
        XCTAssertEqual(d8, .skip(.hidden))
    }
}
