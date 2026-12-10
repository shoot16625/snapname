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
        let input = Prompt.input(for: ImageAnalysis(
            recognizedText: "Claude\nTasks\nWeekly planning for the design review", labels: [], appName: "Google Chrome"))
        XCTAssertFalse(input.localizedCaseInsensitiveContains("chrome"), input)
        XCTAssertTrue(input.contains("a web browser"), input)
        XCTAssertTrue(input.contains("Claude"), input)
    }

    func testInputKeepsOtherAppNamesAsHint() {
        let input = Prompt.input(for: ImageAnalysis(
            recognizedText: "Deploy error in #releases: build 1423 failed on main", labels: [], appName: "Slack"))
        XCTAssertTrue(input.contains("Slack"), input)
    }

    /// A capture with almost no text (a logo, an icon, a diagram cut out of a window) is named from the image;
    /// the app it was taken in does not name it ("slack-logo" for a GitHub logo captured over Slack).
    func testSparseScreenshotLeavesOutFrontmostApp() {
        let input = Prompt.input(for: ImageAnalysis(recognizedText: "C\nF", labels: ["logo"], appName: "Slack"))
        XCTAssertFalse(input.contains("Slack"), input)
        XCTAssertFalse(input.contains("Frontmost app"), input)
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
        XCTAssertTrue(localized.contains("keywords: 3 to 8 search keywords, mixing Japanese and English"), localized)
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

    func testInstructionsAskForConcreteSubjectFirst() {
        for language in [NameLanguage.english, .localized, .bilingual] {
            let text = Prompt.instructions(for: language)
            XCTAssertTrue(text.contains("start slug with the concrete subject"), text)
            XCTAssertTrue(text.contains("Terminal, Xcode, Slack or VS Code"), text)
            XCTAssertTrue(text.contains("proper nouns seen on screen"), text)
            for generic in ["recording", "screen", "video", "quicktime", "naming", "page", "app", "document",
                            "overview", "management", "saas"] {
                XCTAssertTrue(text.contains(generic), generic)
            }
        }
    }

    func testInstructionsForbidInventedJapaneseKeywords() {
        let bilingual = Prompt.instructions(for: .bilingual)
        XCTAssertTrue(bilingual.contains("a Japanese translation of one of the English keywords"), bilingual)
        XCTAssertTrue(bilingual.contains("Japanese words that appear in the on-screen text"), bilingual)
        for language in [NameLanguage.english, .localized, .bilingual] {
            let text = Prompt.instructions(for: language)
            XCTAssertTrue(text.contains("keep their original spelling"), text)
        }
    }

    func testInputMarksScreenRecordingAsContextOnly() {
        let recording = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy", labels: [], isScreenRecording: true))
        XCTAssertTrue(recording.contains("screen recording"), recording)
        XCTAssertTrue(recording.contains("not the fact that it was recorded"), recording)
        let still = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy", labels: []))
        XCTAssertFalse(still.localizedCaseInsensitiveContains("recording"), still)
    }

    func testInputDropsTheScreenshotLabel() {
        let input = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy", labels: ["screenshot", "document", "text"]))
        XCTAssertTrue(input.contains("Labels: document, text"), input)
        XCTAssertFalse(input.contains("screenshot"), input)
        let only = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy", labels: ["Screenshot"]))
        XCTAssertFalse(only.contains("Labels"), only)
    }

    func testFieldDescriptionsCarryTheRules() {
        XCTAssertTrue(Prompt.FieldDescription.slug.contains("first the product, service, app or tool"))
        XCTAssertTrue(Prompt.FieldDescription.keywordsJapanese.contains("translation of one of the English keywords"))
        XCTAssertTrue(Prompt.FieldDescription.keywordsJapanese.contains("original spelling"))
    }

    func testNothingToReadWithoutTextOrLabels() {
        XCTAssertFalse(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "", labels: [])))
        XCTAssertFalse(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: " \n", labels: ["screenshot"], appName: "Finder")))
        XCTAssertTrue(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "Deploy", labels: [])))
        XCTAssertTrue(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "", labels: ["sky"])))
    }

    func testStrayCharactersAreNothingToRead() {
        // A logo cut off at the edge leaves a letter or two; a text-only model invents a name from them.
        XCTAssertFalse(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "P", labels: [])))
        XCTAssertFalse(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "P\n·\n4", labels: ["screenshot"])))
        XCTAssertTrue(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "Git", labels: [])))
        XCTAssertTrue(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "P", labels: ["dog"])))
    }

    func testFoundationModelsRefusesToGuessFromNothing() async {
        // A wallpaper with no text and no labels: the model would invent a name, so it is not asked.
        do {
            _ = try await FoundationModelsGenerator().suggest(
                for: ImageAnalysis(recognizedText: "", labels: []), imageURL: URL(fileURLWithPath: "/dev/null"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NameGeneratorError, .nothingToRead)
        }
    }
}
