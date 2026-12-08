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
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "請求書の確認画面", labels: [], appName: "Safari"), imageURL: img)
        XCTAssertEqual(s.slug, "safari")
        XCTAssertTrue(s.keywords.contains("請求書"))
        XCTAssertNotNil(s.slugLocalized)
    }

    func testFallbackLastResortIsScreenshot() async throws {
        let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "", labels: [], appName: nil), imageURL: img)
        XCTAssertEqual(s.slug, "screenshot")
    }
}
