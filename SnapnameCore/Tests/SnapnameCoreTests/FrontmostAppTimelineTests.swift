import XCTest
@testable import SnapnameCore

final class FrontmostAppTimelineTests: XCTestCase {
    func testTimelinePicksAppAtCaptureTime() {
        var t = FrontmostAppTimeline(); let t0 = Date()
        t.record("Slack", at: t0); t.record("Finder", at: t0 + 4)
        XCTAssertEqual(t.name(at: t0 + 2), "Slack")
        XCTAssertEqual(t.name(at: t0 + 5), "Finder")
    }

    func testNilBeforeFirstRecord() {
        var t = FrontmostAppTimeline(); let t0 = Date()
        t.record("Slack", at: t0)
        XCTAssertNil(t.name(at: t0 - 1))
    }

    func testTimelineKeepsLatestEvenIfOld() {
        var t = FrontmostAppTimeline(); let now = Date()
        t.record("Slack", at: now - 60)
        XCTAssertEqual(t.name(at: now), "Slack")
    }

    func testOldEntriesDroppedExceptLatest() {
        var t = FrontmostAppTimeline(window: 30); let now = Date()
        t.record("A", at: now - 100); t.record("B", at: now - 90); t.record("C", at: now - 10)
        XCTAssertNil(t.name(at: now - 95))
        XCTAssertEqual(t.name(at: now), "C")
    }
}
