import XCTest
import ArgumentParser
import SnapnameCore
@testable import snapname

final class CLIOptionsTests: XCTestCase {
    func testDefaultsMapToSpecDefaults() throws {
        let o = try CommonOptions.parse([])
        XCTAssertEqual(o.providerSettings(), ProviderSettings())
        XCTAssertEqual(o.nameOptions(), NameOptions())
    }

    func testFlagsMapToSettings() throws {
        let o = try CommonOptions.parse(["--provider", "ollama", "--model", "llava", "--send-image", "--lang", "english", "--no-timestamp", "--max-length", "40"])
        XCTAssertEqual(o.providerSettings().provider, .ollama)
        XCTAssertEqual(o.providerSettings().ollamaModel, "llava")
        XCTAssertTrue(o.providerSettings().ollamaSendImage)
        XCTAssertEqual(o.nameOptions(), NameOptions(language: .english, includeTimestamp: false, maxLength: 40))
    }

    func testRejectsUnknownProvider() {
        XCTAssertThrowsError(try CommonOptions.parse(["--provider", "openai"]))
    }
}
