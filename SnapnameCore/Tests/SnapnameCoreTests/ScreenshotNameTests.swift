import XCTest
@testable import SnapnameCore

final class ScreenshotNameTests: XCTestCase {
    func testDefaultNamesHaveTimestamp() {
        for name in [
            "ss_ 2026-12-08 17.04.33",
            "Screenshot 2026-12-08 at 17.04.33",
            "スクリーンショット 2026-12-08 17.04.33",
            "Screen Recording 2026-12-08 at 9.04.33",
            "Screenshot 2026-12-08 at 5.04.33 PM",
            "Screenshot 2026-12-08 at 5.04.33\u{202F}PM",
            "スクリーンショット 2026-12-08 午後5.04.33",
            "スクリーンショット 2026-12-08 午後 5.04.33",
            "ss_ 2026-12-08 17.04.33 (2)",
            "Screenshot 2026-12-08 at 17:04:33",
        ] {
            XCTAssertTrue(ScreenshotName.hasDefaultTimestamp(name), name)
        }
    }

    func testHandGivenNamesHaveNoTimestamp() {
        for name in ["利用開始日", "会員情報", "ISO-27001", "2026-12-08_1714_google-chrome-tasks", "invoice", "2026-12-08", ""] {
            XCTAssertFalse(ScreenshotName.hasDefaultTimestamp(name), name)
        }
    }
}
