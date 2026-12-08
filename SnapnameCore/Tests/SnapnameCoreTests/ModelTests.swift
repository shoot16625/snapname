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
}
