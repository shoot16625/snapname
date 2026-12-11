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

    /// A Japanese title: the English slug keeps what it can, and the Japanese name is the whole title,
    /// not the first nouns of the page ("インフラ-構成図-テナント").
    func testFallbackLocalizedNameIsTheMainHeading() async throws {
        let lines = [
            TextLine(text: "knit インフラ構成図", height: 0.04, top: 0.05),
            TextLine(text: "AWS CDK (infra/)。テナントごとのスタック", height: 0.012, top: 0.10),
            TextLine(text: "テナントスタック", height: 0.012, top: 0.16),
            TextLine(text: "Lambda worker", height: 0.012, top: 0.22),
        ]
        let text = lines.map(\.text).joined(separator: "\n")
        let s = try await KeywordGenerator().suggest(
            for: .init(recognizedText: text, labels: ["document"], appName: nil, textLines: lines), imageURL: img)
        XCTAssertEqual(s.slug, "knit")
        XCTAssertEqual(s.slugLocalized, "knit インフラ構成図")
    }
}
