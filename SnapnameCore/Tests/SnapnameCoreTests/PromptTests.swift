import XCTest
@testable import SnapnameCore

final class PromptTests: XCTestCase {
    func testBrowsersAreRecognized() {
        for name in ["Google Chrome", "Chrome", "Google Chrome Canary", "Chromium", "Safari", "Safari Technology Preview",
                     "Arc", "Firefox", "Firefox Developer Edition", "Microsoft Edge", "Brave Browser", "Opera", "Opera GX",
                     "Vivaldi", "Orion", "Dia", "google chrome"] {
            XCTAssertTrue(Prompt.isWebBrowser(name), name)
        }
    }

    func testOtherAppsAreNotBrowsers() {
        for name in ["Slack", "Archive Utility", "Dialog", "Xcode", "Claude", "Preview", "Edgeview", "Finder", ""] {
            XCTAssertFalse(Prompt.isWebBrowser(name), name)
        }
    }

    func testAppHintHidesBrowserName() {
        XCTAssertEqual(Prompt.appHint(for: "Google Chrome"), "a web browser")
        XCTAssertEqual(Prompt.appHint(for: "Safari"), "a web browser")
        XCTAssertEqual(Prompt.appHint(for: "Slack"), "Slack")
        XCTAssertNil(Prompt.appHint(for: nil))
        XCTAssertNil(Prompt.appHint(for: ""))
    }

    func testInputNeverNamesTheBrowser() {
        let input = Prompt.input(for: ImageAnalysis(recognizedText: "Claude\nTasks", labels: [], appName: "Google Chrome"))
        XCTAssertFalse(input.localizedCaseInsensitiveContains("chrome"), input)
        XCTAssertTrue(input.contains("a web browser"), input)
        XCTAssertTrue(input.contains("Claude"), input)
    }

    func testInputKeepsOtherAppNamesAsHint() {
        let input = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy error", labels: [], appName: "Slack"))
        XCTAssertTrue(input.contains("Slack"), input)
    }

    func testKeywordInstructionsFollowLanguage() {
        let english = Prompt.instructions(for: .english)
        XCTAssertTrue(english.contains("keywords: 3 to 8 search keywords in English only"), english)
        XCTAssertFalse(english.contains("keywordsJapanese"), english)
        let bilingual = Prompt.instructions(for: .bilingual)
        XCTAssertTrue(bilingual.contains("keywordsEnglish:"), bilingual)
        XCTAssertTrue(bilingual.contains("keywordsJapanese:"), bilingual)
        XCTAssertTrue(bilingual.contains("even when the screen is in English"), bilingual)
        let localized = Prompt.instructions(for: .localized)
        XCTAssertTrue(localized.contains("keywords: 3 to 8 search keywords, mixing Japanese and English."), localized)
    }

    func testMergeInterleavesAndDedupesCaseInsensitively() {
        XCTAssertEqual(
            Prompt.mergeKeywords(english: ["Claude", "tasks", " ", "AI"], japanese: ["タスク", "claude", "一覧"]),
            ["Claude", "タスク", "tasks", "一覧", "AI"])
        XCTAssertEqual(Prompt.mergeKeywords(english: ["a", "b"], japanese: []), ["a", "b"])
        XCTAssertEqual(Prompt.mergeKeywords(english: [], japanese: ["日本"]), ["日本"])
    }

    func testInstructionsPutScreenContentFirst() {
        let text = Prompt.instructions(for: .bilingual)
        XCTAssertTrue(text.contains("only a hint"), text)
        XCTAssertTrue(text.contains("Never put a web browser's name"), text)
        XCTAssertTrue(text.contains("site or service name"), text)
    }
}
