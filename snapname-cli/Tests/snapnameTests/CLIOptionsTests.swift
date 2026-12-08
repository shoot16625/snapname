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

    func testOllamaURLValidation() throws {
        let ok = try CommonOptions.parse(["--ollama-url", "http://192.168.0.5:11434"])
        XCTAssertEqual(ok.providerSettings().ollamaURL.absoluteString, "http://192.168.0.5:11434")
        XCTAssertNoThrow(try CommonOptions.parse(["--ollama-url", "https://example.com"]))
        for bad in ["localhost:11434", "not a url", "ftp://host", "http://", ""] {
            XCTAssertThrowsError(try CommonOptions.parse(["--ollama-url", bad]), bad)
        }
    }

    func testRejectsNonPositiveNumbers() {
        XCTAssertThrowsError(try CommonOptions.parse(["--timeout", "0"]))
        XCTAssertThrowsError(try CommonOptions.parse(["--timeout", "-1"]))
        XCTAssertThrowsError(try CommonOptions.parse(["--timeout", "nan"]))
        XCTAssertThrowsError(try CommonOptions.parse(["--max-length", "0"]))
        XCTAssertEqual(try CommonOptions.parse(["--timeout", "2.5"]).providerSettings().timeoutSeconds, 2.5)
    }

    func testLocalizedLanguage() throws {
        XCTAssertEqual(try CommonOptions.parse(["--lang", "localized"]).nameOptions().language, .localized)
    }
}
