import XCTest
@testable import SnapnameCore

final class ScreenCaptureDetectorTests: XCTestCase {
    func testDetectsByAttribute() throws {
        let d = TempDirectory(); let url = d.touch("foo.png")
        XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(url))
        let plist = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        XCTAssertTrue(ScreenCaptureDetector.isScreenCapture(url))
    }

    func testDetectsByNameJapanese() {
        let d = TempDirectory()
        XCTAssertTrue(ScreenCaptureDetector.isScreenCapture(d.touch("スクリーンショット 2026-12-08 14.32.10.png")))
    }

    func testDetectsScreenRecordingName() {
        let d = TempDirectory()
        XCTAssertTrue(ScreenCaptureDetector.isScreenCapture(d.touch("Screen Recording 2026-12-08 at 14.32.10.mov")))
    }

    func testRejectsOtherFiles() {
        let d = TempDirectory()
        XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(d.touch("invoice.pdf")))
        XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(d.touch("Screenshot 2026-12-08.txt")))
    }

    func testExplicitFalseAttributeWins() throws {
        let d = TempDirectory()
        let url = d.touch("スクリーンショット 2026-12-08 14.32.10.png")
        let plist = try PropertyListSerialization.data(fromPropertyList: false, format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(url))
    }
}
