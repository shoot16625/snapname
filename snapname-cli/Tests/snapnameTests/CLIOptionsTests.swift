import XCTest
import ArgumentParser
import SnapnameCore
@testable import snapname

final class CLIOptionsTests: XCTestCase {
    func testDefaultsMapToSpecDefaults() throws {
        let o = try CommonOptions.parse([])
        XCTAssertEqual(o.resolve(base: SnapnameSettings()), SnapnameSettings())
    }

    func testFlagsMapToSettings() throws {
        let o = try CommonOptions.parse(["--provider", "ollama", "--model", "llava", "--send-image", "--lang", "english", "--no-timestamp", "--max-length", "40"])
        let r = o.resolve(base: SnapnameSettings())
        XCTAssertEqual(r.provider.provider, .ollama)
        XCTAssertEqual(r.provider.ollamaModel, "llava")
        XCTAssertTrue(r.provider.ollamaSendImage)
        XCTAssertEqual(r.naming, NameOptions(language: .english, includeTimestamp: false, maxLength: 40))
    }

    func testRejectsUnknownProvider() {
        XCTAssertThrowsError(try CommonOptions.parse(["--provider", "openai"]))
    }

    func testOllamaURLValidation() throws {
        let ok = try CommonOptions.parse(["--ollama-url", "http://192.168.0.5:11434"])
        XCTAssertEqual(ok.resolve(base: SnapnameSettings()).provider.ollamaURL.absoluteString, "http://192.168.0.5:11434")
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
        XCTAssertEqual(try CommonOptions.parse(["--timeout", "2.5"]).resolve(base: SnapnameSettings()).provider.timeoutSeconds, 2.5)
    }

    func testFlagsOverrideOnlyWhatIsGiven() throws {
        var base = SnapnameSettings()
        base.provider.provider = .ollama
        base.naming.language = .english
        base.naming.includeTimestamp = false
        base.provider.ollamaSendImage = true
        let r = try CommonOptions.parse(["--lang", "localized"]).resolve(base: base)
        XCTAssertEqual(r.provider.provider, .ollama)
        XCTAssertEqual(r.naming.language, .localized)
        XCTAssertFalse(r.naming.includeTimestamp)
        XCTAssertTrue(r.provider.ollamaSendImage)
        XCTAssertEqual(r.provider.ollamaURL, base.provider.ollamaURL)
    }

    func testAbsentFlagsKeepBaseTimestampAndSettingsValidatedOnlyWhenGiven() throws {
        var base = SnapnameSettings()
        base.naming.timestampFormat = "yyyy"
        let r = try CommonOptions.parse(["--no-timestamp"]).resolve(base: base)
        XCTAssertFalse(r.naming.includeTimestamp)
        XCTAssertEqual(r.naming.timestampFormat, "yyyy")
    }

    func testLocalizedLanguage() throws {
        XCTAssertEqual(try CommonOptions.parse(["--lang", "localized"]).resolve(base: SnapnameSettings()).naming.language, .localized)
    }
}

final class RemoteWarningTests: XCTestCase {
    func testNoWarningForLocalOllama() throws {
        for url in ["http://localhost:11434", "http://127.0.0.1:11434"] {
            let o = try CommonOptions.parse(["--provider", "ollama", "--ollama-url", url])
            XCTAssertNil(o.remoteWarning(for: o.resolve(base: SnapnameSettings())), url)
        }
    }

    func testWarningForRemoteOllama() throws {
        let o = try CommonOptions.parse(["--provider", "ollama", "--ollama-url", "http://192.168.0.5:11434"])
        XCTAssertEqual(o.remoteWarning(for: o.resolve(base: SnapnameSettings())), "warning: screen text will be sent to 192.168.0.5")
    }

    func testWarningMentionsImageWhenSendImageFlagIsGiven() throws {
        let o = try CommonOptions.parse(["--provider", "ollama", "--ollama-url", "http://192.168.0.5:11434", "--send-image"])
        XCTAssertEqual(o.remoteWarning(for: o.resolve(base: SnapnameSettings())),
                       "warning: screen text and the image (image sending is on) will be sent to 192.168.0.5")
    }

    func testWarningMentionsImageWhenSettingsFileSendsImage() throws {
        var base = SnapnameSettings()
        base.provider.provider = .ollama
        base.provider.ollamaURL = URL(string: "http://192.168.0.5:11434")!
        base.provider.ollamaSendImage = true
        let o = try CommonOptions.parse([])
        XCTAssertEqual(o.remoteWarning(for: o.resolve(base: base)),
                       "warning: screen text and the image (image sending is on) will be sent to 192.168.0.5")
    }

    func testNoWarningForOtherProviders() throws {
        let o = try CommonOptions.parse(["--provider", "keywords", "--ollama-url", "http://192.168.0.5:11434"])
        XCTAssertNil(o.remoteWarning(for: o.resolve(base: SnapnameSettings())))
    }

    func testWarningWhenRemoteComesFromSettingsFile() throws {
        var base = SnapnameSettings()
        base.provider.provider = .ollama
        base.provider.ollamaURL = URL(string: "http://192.168.0.5:11434")!
        let o = try CommonOptions.parse([])
        XCTAssertNotNil(o.remoteWarning(for: o.resolve(base: base)))
    }

    // MARK: LM Studio

    func testLMStudioOptionsMapToSettings() throws {
        let o = try CommonOptions.parse(["--provider", "lmstudio", "--lmstudio-url", "http://localhost:4321", "--model", "google/gemma-3-4b"])
        let r = o.resolve(base: SnapnameSettings())
        XCTAssertEqual(r.provider.provider, .lmstudio)
        XCTAssertEqual(r.provider.lmStudioURL.absoluteString, "http://localhost:4321")
        XCTAssertEqual(r.provider.lmStudioModel, "google/gemma-3-4b")
        XCTAssertEqual(r.provider.ollamaModel, ProviderSettings().ollamaModel)
    }

    func testModelGoesToLMStudioWhenSettingsFileChoseIt() throws {
        var base = SnapnameSettings()
        base.provider.provider = .lmstudio
        let r = try CommonOptions.parse(["--model", "m"]).resolve(base: base)
        XCTAssertEqual(r.provider.lmStudioModel, "m")
    }

    func testLMStudioURLValidation() {
        XCTAssertThrowsError(try CommonOptions.parse(["--lmstudio-url", "localhost:1234"]))
    }

    func testWarningForRemoteLMStudio() throws {
        let o = try CommonOptions.parse(["--provider", "lmstudio", "--lmstudio-url", "http://192.168.0.5:1234"])
        XCTAssertEqual(o.remoteWarning(for: o.resolve(base: SnapnameSettings())), "warning: screen text will be sent to 192.168.0.5")
        let local = try CommonOptions.parse(["--provider", "lmstudio"])
        XCTAssertNil(local.remoteWarning(for: local.resolve(base: SnapnameSettings())))
    }

    func testNoPlaceTurnsThePlaceOff() throws {
        XCTAssertTrue(try CommonOptions.parse([]).resolve(base: SnapnameSettings()).includePlace)
        XCTAssertFalse(try CommonOptions.parse(["--no-place"]).resolve(base: SnapnameSettings()).includePlace)
    }
}
