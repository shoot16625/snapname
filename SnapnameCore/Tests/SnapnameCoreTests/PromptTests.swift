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

    func testInstructionsPutScreenContentFirst() {
        let text = Prompt.instructions
        XCTAssertTrue(text.contains("only a hint"), text)
        XCTAssertTrue(text.contains("Never put a web browser's name"), text)
        XCTAssertTrue(text.contains("site or service name"), text)
    }
}
