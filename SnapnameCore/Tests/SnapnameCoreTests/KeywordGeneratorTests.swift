import XCTest
@testable import SnapnameCore

final class KeywordGeneratorTests: XCTestCase {
    let img = URL(fileURLWithPath: "/dev/null")

    func testFallbackUsesMostFrequentEnglishWords() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "Deploy error\nDeploy failed on main\nerror code 500", labels: [], appName: "Slack"), imageURL: img)
        XCTAssertEqual(s.slug, "deploy-error-failed-main")
        XCTAssertTrue(s.keywords.contains("Slack"))
    }

    func testFallbackUsesLabelsWhenNoText() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "", labels: ["mountain", "sky", "snow"], appName: nil), imageURL: img)
        XCTAssertEqual(s.slug, "mountain-sky")
    }

    func testFallbackJapaneseOnlyTextUsesAppNameAndLocalized() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "請求書の確認画面", labels: [], appName: "Slack"), imageURL: img)
        XCTAssertEqual(s.slug, "slack")
        XCTAssertTrue(s.keywords.contains("請求書"))
        XCTAssertNotNil(s.slugLocalized)
    }

    /// A browser shows someone else's content; its name says nothing about the screen.
    func testFallbackNeverUsesBrowserName() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "請求書の確認画面", labels: [], appName: "Google Chrome"), imageURL: img)
        XCTAssertEqual(s.slug, "screenshot")
        XCTAssertFalse(s.keywords.contains { $0.localizedCaseInsensitiveContains("chrome") }, "\(s.keywords)")
    }

    func testFallbackLastResortIsScreenshot() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "", labels: [], appName: nil), imageURL: img)
        XCTAssertEqual(s.slug, "screenshot")
    }
}
