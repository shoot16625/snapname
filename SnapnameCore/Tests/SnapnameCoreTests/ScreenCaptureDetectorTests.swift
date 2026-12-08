import XCTest
@testable import SnapnameCore

final class ScreenCaptureDetectorTests: XCTestCase {
    func testDetectsByAttribute() async throws {
        let d = TempDirectory(); let url = d.touch("foo.png")
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertFalse(detected)
        let plist = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        let detectedAfter = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertTrue(detectedAfter)
    }

    func testDetectsByNameJapanese() async throws {
        let d = TempDirectory()
        let detected = await ScreenCaptureDetector.isScreenCapture(d.touch("スクリーンショット 2026-12-08 14.32.10.png"))
        XCTAssertTrue(detected)
    }

    func testDetectsScreenRecordingName() async throws {
        let d = TempDirectory()
        let detected = await ScreenCaptureDetector.isScreenCapture(d.touch("Screen Recording 2026-12-08 at 14.32.10.mov"))
        XCTAssertTrue(detected)
    }

    func testRejectsOtherFiles() async throws {
        let d = TempDirectory()
        let detected = await ScreenCaptureDetector.isScreenCapture(d.touch("invoice.pdf"))
        XCTAssertFalse(detected)
        let detected2 = await ScreenCaptureDetector.isScreenCapture(d.touch("Screenshot 2026-12-08.txt"))
        XCTAssertFalse(detected2)
    }

    func testExplicitFalseAttributeWins() async throws {
        let d = TempDirectory()
        let url = d.touch("スクリーンショット 2026-12-08 14.32.10.png")
        let plist = try PropertyListSerialization.data(fromPropertyList: false, format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertFalse(detected)
    }

    func testDetectsRecordingByQuickTimeAuthor() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("ss_ 2026-12-08 17.38.15.mov")
        try await MovieFixture.write(to: url, author: "ReplayKitRecording")
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertTrue(detected)
    }

    func testRejectsMovieWithoutAuthor() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("ss_ 2026-12-08 17.38.15.mov")
        try await MovieFixture.write(to: url, author: nil)
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertFalse(detected)
    }

    func testRejectsMovieWithOtherAuthor() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("holiday.mov")
        try await MovieFixture.write(to: url, author: "Someone")
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertFalse(detected)
    }

    func testExplicitFalseAttributeBeatsAuthor() async throws {
        let d = TempDirectory()
        let url = d.url.appendingPathComponent("ss_ 2026-12-08 17.38.15.mov")
        try await MovieFixture.write(to: url, author: "ReplayKitRecording")
        let plist = try PropertyListSerialization.data(fromPropertyList: false, format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        let detected = await ScreenCaptureDetector.isScreenCapture(url)
        XCTAssertFalse(detected)
    }
}
