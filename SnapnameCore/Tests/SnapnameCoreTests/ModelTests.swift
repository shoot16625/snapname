import XCTest
@testable import SnapnameCore

final class ModelTests: XCTestCase {
    func testNameOptionsDefaults() {
        let o = NameOptions()
        XCTAssertEqual(o.language, .bilingual)
        XCTAssertTrue(o.includeTimestamp)
        XCTAssertEqual(o.timestampFormat, "yyyy-MM-dd_HHmm")
        XCTAssertEqual(o.maxLength, 60)
    }

    func testNameOptionsPartialInit() {
        let o = NameOptions(language: .english, includeTimestamp: false, maxLength: 40)
        XCTAssertEqual(o.language, .english)
        XCTAssertFalse(o.includeTimestamp)
        XCTAssertEqual(o.timestampFormat, "yyyy-MM-dd_HHmm")
        XCTAssertEqual(o.maxLength, 40)
    }

    func testNameSuggestionRoundTripsJSON() throws {
        let s = NameSuggestion(slug: "slack-error", slugLocalized: "スラックのエラー", keywords: ["slack", "エラー"])
        XCTAssertEqual(try JSONDecoder().decode(NameSuggestion.self, from: JSONEncoder().encode(s)), s)
    }

    func testRenameRecordDoesNotPersistWarnings() throws {
        let u = URL(fileURLWithPath: "/tmp/a.png")
        let rec = RenameRecord(id: UUID(), originalURL: u, renamedURL: u, addedTags: ["x"], date: Date(timeIntervalSince1970: 0), warnings: [.tagsFailed])
        let data = try JSONEncoder().encode(rec)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("warnings"))
        XCTAssertEqual(try JSONDecoder().decode(RenameRecord.self, from: data).warnings, [])
    }
}
