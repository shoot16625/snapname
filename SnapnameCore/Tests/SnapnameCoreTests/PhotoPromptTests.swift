import XCTest
@testable import SnapnameCore

final class PhotoPromptTests: XCTestCase {
    private let photo = ImageAnalysis(recognizedText: "", labels: ["bottle", "screenshot"], appName: "Slack", isPhoto: true, place: "Ebisu")

    func testPhotoInputHasNoAppHintAndShowsPlace() {
        let input = Prompt.input(for: photo)
        XCTAssertFalse(input.contains("Frontmost app"), input)
        XCTAssertFalse(input.contains("Slack"), input)
        XCTAssertTrue(input.contains("Place: Ebisu"), input)
        XCTAssertTrue(input.contains("camera photo"), input)
        XCTAssertTrue(input.contains("Labels: bottle"), input)
        XCTAssertFalse(input.contains("Text on screen"), input)
    }

    func testPhotoTextIsLabeledAsTextInThePhoto() {
        var a = photo
        a.recognizedText = "CARTE DES VINS"
        XCTAssertTrue(Prompt.input(for: a).contains("Text in the photo:\nCARTE DES VINS"))
    }

    func testPhotoInstructionsDifferFromScreenshots() {
        for language in NameLanguage.allCases {
            let p = Prompt.instructions(for: language, photo: true)
            XCTAssertTrue(p.contains("photo"), p)
            XCTAssertFalse(p.contains("screenshots and screen recordings"), p)
            XCTAssertEqual(Prompt.instructions(for: language, photo: false), Prompt.instructions(for: language))
        }
    }

    func testPhotoWithOnlyAPlaceHasSomethingToRead() {
        let a = ImageAnalysis(recognizedText: "", labels: [], isPhoto: true, place: "Ebisu")
        XCTAssertTrue(Prompt.hasSomethingToRead(a))
        XCTAssertFalse(Prompt.hasSomethingToRead(ImageAnalysis(recognizedText: "", labels: [], isPhoto: true)))
    }

    func testPhotoGetsTheLongerTimeout() async {
        let slow = MockGenerator(name: "slow", result: .success(.init(slug: "wine-bar")), delay: .milliseconds(500))
        let chain = GeneratorChain(generators: [slow], timeout: .milliseconds(200))
        let img = URL(fileURLWithPath: "/dev/null")
        let wordy = ImageAnalysis(recognizedText: String(repeating: "Deploy failed on main ", count: 3), labels: [])
        let (_, screenshotUsed) = await chain.suggest(for: wordy, imageURL: img)
        XCTAssertEqual(screenshotUsed, "keywords")
        let (s, photoUsed) = await chain.suggest(for: photo, imageURL: img)
        XCTAssertEqual(photoUsed, "slow")
        XCTAssertEqual(s.slug, "wine-bar")
    }

    // A screenshot with little text is shown to the model too, so it gets the longer timeout as well.
    func testScreenshotWithLittleTextGetsTheLongerTimeout() async {
        let slow = MockGenerator(name: "slow", result: .success(.init(slug: "diagram")), delay: .milliseconds(500))
        let chain = GeneratorChain(generators: [slow], timeout: .milliseconds(200))
        let (_, used) = await chain.suggest(
            for: ImageAnalysis(recognizedText: "Deploy", labels: []), imageURL: URL(fileURLWithPath: "/dev/null"))
        XCTAssertEqual(used, "slow")
    }
}

final class WantsImageTests: XCTestCase {
    func testPhotoWantsTheImage() {
        XCTAssertTrue(Prompt.wantsImage(ImageAnalysis(recognizedText: String(repeating: "wine list ", count: 20), labels: [], isPhoto: true)))
    }

    func testScreenshotWithLittleTextWantsTheImage() {
        XCTAssertTrue(Prompt.wantsImage(ImageAnalysis(recognizedText: "", labels: [])))
        XCTAssertTrue(Prompt.wantsImage(ImageAnalysis(recognizedText: "Q3 売上 推移", labels: [])))
    }

    func testScreenshotWithEnoughTextIsNamedFromTheText() {
        let text = "Pull request #42: Fix the deploy script so staging builds pass"
        XCTAssertFalse(Prompt.wantsImage(ImageAnalysis(recognizedText: text, labels: [])))
    }
}

final class SparseScreenshotNoteTests: XCTestCase {
    /// With almost no text the screen has no language to follow, so the localized name is Japanese, as for a photo.
    func testNoteAsksForAJapaneseLocalizedName() {
        XCTAssertTrue(Prompt.sparseScreenshotNote.contains("slugLocalized in Japanese"))
    }
}

final class PhotoSchemaTests: XCTestCase {
    private func slugDescription(_ format: [String: Any]) -> String? {
        ((format["properties"] as? [String: Any])?["slug"] as? [String: Any])?["description"] as? String
    }

    /// A photo's slug is what it shows; the screenshot wording ("the product, service, app or tool shown") misleads.
    func testPhotoSchemaDescribesTheSubject() {
        for language in [NameLanguage.english, .localized, .bilingual] {
            XCTAssertEqual(slugDescription(OllamaGenerator.format(for: language, photo: true)), Prompt.FieldDescription.photoSlug)
            XCTAssertEqual(slugDescription(OllamaGenerator.format(for: language)), Prompt.FieldDescription.slug)
        }
    }

    func testPhotoInstructionsAskForFewWords() {
        let p = Prompt.instructions(for: .bilingual, photo: true)
        XCTAssertTrue(p.contains("1 to 4"), p)
        XCTAssertTrue(p.contains("leave out generic words"), p)
    }
}
