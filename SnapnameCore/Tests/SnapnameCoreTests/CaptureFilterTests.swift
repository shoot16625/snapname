import XCTest
@testable import SnapnameCore

final class CaptureFilterTests: XCTestCase {
    private let shot = "スクリーンショット 2026-12-08 14.32.10.png"

    func testScreenshotIsProcessed() {
        let d = TempDirectory()
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: false).decision(for: d.touch(shot)), .process)
    }

    func testMissingSkipped() {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent(shot)
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: url), .skip(.missing))
    }

    func testDirectorySkipped() throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("スクリーンショット 2026-12-08 14.32.10.png", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: url), .skip(.directory))
    }

    func testMovSkippedWhenRecordingsDisabled() {
        let d = TempDirectory()
        let url = d.touch("画面収録 2026-12-08 14.32.10.mov")
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: false).decision(for: url), .skip(.recordingDisabled))
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: url), .process)
    }

    func testNonScreenshotSkipped() {
        let d = TempDirectory()
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: d.touch("notes.png")), .skip(.notScreenCapture))
    }

    func testProcessedSkipped() throws {
        let d = TempDirectory()
        let url = d.touch(shot)
        try FileTagger.markProcessed(url)
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: url), .skip(.alreadyProcessed))
    }

    func testHiddenSkipped() {
        let d = TempDirectory()
        let url = d.touch("." + shot)
        XCTAssertEqual(CaptureFilter(includeScreenRecordings: true).decision(for: url), .skip(.hidden))
    }
}
