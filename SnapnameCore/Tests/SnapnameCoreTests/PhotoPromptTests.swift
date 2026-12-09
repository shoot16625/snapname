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
        let (_, screenshotUsed) = await chain.suggest(for: ImageAnalysis(recognizedText: "Deploy", labels: []), imageURL: img)
        XCTAssertEqual(screenshotUsed, "keywords")
        let (s, photoUsed) = await chain.suggest(for: photo, imageURL: img)
        XCTAssertEqual(photoUsed, "slow")
        XCTAssertEqual(s.slug, "wine-bar")
    }
}
