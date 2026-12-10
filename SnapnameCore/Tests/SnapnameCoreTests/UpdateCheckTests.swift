import XCTest
@testable import SnapnameCore

final class UpdateCheckTests: XCTestCase {
    func testIsNewer() {
        XCTAssertTrue(UpdateCheck.isNewer("v0.2.1", than: "0.2.0"))
        XCTAssertTrue(UpdateCheck.isNewer("0.10.0", than: "0.9.9"))
        XCTAssertTrue(UpdateCheck.isNewer("1.0", than: "0.9.9"))
        XCTAssertFalse(UpdateCheck.isNewer("v0.2.0", than: "0.2.0"))
        XCTAssertFalse(UpdateCheck.isNewer("0.2", than: "0.2.0"))
        XCTAssertFalse(UpdateCheck.isNewer("0.1.9", than: "0.2.0"))
        XCTAssertFalse(UpdateCheck.isNewer("v0.3.0-beta", than: "0.2.0"))
        XCTAssertFalse(UpdateCheck.isNewer("", than: "0.2.0"))
    }

    func testParsesLatestRelease() {
        let json = Data(#"{"tag_name":"v0.3.0","html_url":"https://github.com/shoot16625/snapname/releases/tag/v0.3.0","draft":false,"prerelease":false}"#.utf8)
        XCTAssertEqual(UpdateCheck.newerRelease(than: "0.2.0", json: json),
                       AvailableUpdate(version: "0.3.0", pageURL: URL(string: "https://github.com/shoot16625/snapname/releases/tag/v0.3.0")!))
        XCTAssertNil(UpdateCheck.newerRelease(than: "0.3.0", json: json))
    }

    func testIgnoresPrereleaseAndBadJSON() {
        let pre = Data(#"{"tag_name":"v0.3.0","html_url":"https://example.com","prerelease":true}"#.utf8)
        XCTAssertNil(UpdateCheck.newerRelease(than: "0.2.0", json: pre))
        XCTAssertNil(UpdateCheck.newerRelease(than: "0.2.0", json: Data("{}".utf8)))
    }
}

final class UpdateCheckOutcomeTests: XCTestCase {
    func testTellsUpToDateFromFailure() {
        let json = Data(#"{"tag_name":"v0.3.0","html_url":"https://github.com/shoot16625/snapname/releases/tag/v0.3.0"}"#.utf8)
        XCTAssertEqual(UpdateCheck.outcome(than: "0.3.0", json: json), .upToDate)
        XCTAssertEqual(UpdateCheck.outcome(than: "0.2.0", json: json),
                       .available(AvailableUpdate(version: "0.3.0", pageURL: URL(string: "https://github.com/shoot16625/snapname/releases/tag/v0.3.0")!)))
        XCTAssertEqual(UpdateCheck.outcome(than: "0.2.0", json: Data("{}".utf8)), .failed)
        // A prerelease is not an update, but the check itself worked.
        let pre = Data(#"{"tag_name":"v0.4.0","html_url":"https://example.com","prerelease":true}"#.utf8)
        XCTAssertEqual(UpdateCheck.outcome(than: "0.3.0", json: pre), .upToDate)
    }
}
