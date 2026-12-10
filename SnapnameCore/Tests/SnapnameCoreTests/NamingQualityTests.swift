import XCTest
@testable import SnapnameCore

/// A screen with a big title at the top, a small sidebar and body text.
private let pageLines: [TextLine] = [
    TextLine(text: "Base UI", height: 0.015, top: 0.05),          // sidebar
    TextLine(text: "Projects", height: 0.015, top: 0.08),         // sidebar
    TextLine(text: "Quarterly Revenue Report", height: 0.045, top: 0.12),
    TextLine(text: "Updated yesterday by the finance team", height: 0.016, top: 0.19),
    TextLine(text: "Revenue grew in every region", height: 0.015, top: 0.30),
    TextLine(text: "See the table below", height: 0.015, top: 0.34),
]

final class ScreenHeadingTests: XCTestCase {
    func testFindsTheLineThatStandsOut() {
        XCTAssertEqual(ScreenHeading.find(in: pageLines), "Quarterly Revenue Report")
    }

    func testJoinsAWrappedHeading() {
        let lines = [
            TextLine(text: "Building Modern Web", height: 0.05, top: 0.10),
            TextLine(text: "Applications with Go", height: 0.05, top: 0.165),
            TextLine(text: "A course by someone", height: 0.015, top: 0.30),
            TextLine(text: "Lesson one", height: 0.015, top: 0.34),
            TextLine(text: "Lesson two", height: 0.015, top: 0.38),
        ]
        XCTAssertEqual(ScreenHeading.find(in: lines), "Building Modern Web Applications with Go")
    }

    func testNoHeadingWhenAllTextIsTheSameSize() {
        // A terminal or code editor: no line is "the title".
        let lines = (0..<10).map { TextLine(text: "line number \($0)", height: 0.015, top: 0.05 + 0.03 * Double($0)) }
        XCTAssertNil(ScreenHeading.find(in: lines))
    }

    func testIgnoresBigTextLowOnTheScreen() {
        let lines = [
            TextLine(text: "Small top line", height: 0.015, top: 0.05),
            TextLine(text: "Another line", height: 0.015, top: 0.10),
            TextLine(text: "Footer Banner", height: 0.06, top: 0.85),
        ]
        XCTAssertNil(ScreenHeading.find(in: lines))
    }

    func testTooFewLinesHaveNoHeading() {
        XCTAssertNil(ScreenHeading.find(in: [TextLine(text: "Hello", height: 0.05, top: 0.1)]))
    }
}

final class NameCheckTests: XCTestCase {
    func testSlugSharingAWordWithTheHeadingIsSpecific() {
        XCTAssertTrue(NameCheck.isSpecific("quarterly-revenue", heading: "Quarterly Revenue Report"))
        // Plural and singular count as the same word.
        XCTAssertTrue(NameCheck.isSpecific("revenue-reports", heading: "Quarterly Revenue Report"))
    }

    func testSlugMissingTheHeadingIsNotSpecific() {
        XCTAssertFalse(NameCheck.isSpecific("base-ui-projects", heading: "Quarterly Revenue Report"))
    }

    func testWithoutAnEnglishHeadingAnySlugPasses() {
        XCTAssertTrue(NameCheck.isSpecific("anything", heading: nil))
        XCTAssertTrue(NameCheck.isSpecific("anything", heading: "四半期の売上"))
        // Only short or stop words: nothing to compare.
        XCTAssertTrue(NameCheck.isSpecific("anything", heading: "Of the AI"))
    }

    func testDropsFillerWords() {
        XCTAssertEqual(NameCheck.dropFiller("claude-screenshot-tasks"), "claude-tasks")
        XCTAssertEqual(NameCheck.dropFiller("terminal-screen-recording"), "terminal")
        XCTAssertEqual(NameCheck.dropFiller("quicktime-recording"), "quicktime-recording", "never empties the slug")
    }
}

final class HeadingPromptTests: XCTestCase {
    func testInputGivesTheMainHeading() {
        var analysis = ImageAnalysis(recognizedText: pageLines.map(\.text).joined(separator: "\n"), labels: [])
        analysis.textLines = pageLines
        let input = Prompt.input(for: analysis)
        XCTAssertTrue(input.contains("Main heading: Quarterly Revenue Report"), input)
    }

    func testInputHasNoHeadingWithoutOne() {
        let input = Prompt.input(for: ImageAnalysis(recognizedText: "Deploy", labels: []))
        XCTAssertFalse(input.contains("Main heading"), input)
    }

    func testInstructionsExplainTheHeading() {
        for language in [NameLanguage.english, .localized, .bilingual] {
            XCTAssertTrue(Prompt.instructions(for: language).contains("Main heading"), "\(language)")
        }
    }
}

final class SpecificityChainTests: XCTestCase {
    let img = URL(fileURLWithPath: "/dev/null")

    func analysis() -> ImageAnalysis {
        var a = ImageAnalysis(recognizedText: pageLines.map(\.text).joined(separator: "\n"), labels: [])
        a.textLines = pageLines
        return a
    }

    func testRejectsASlugThatMissesTheHeading() async {
        let chain = GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "base-ui-projects")))])
        let (s, used) = await chain.suggest(for: analysis(), imageURL: img)
        XCTAssertEqual(used, "keywords")
        XCTAssertTrue(s.slug.hasPrefix("quarterly-revenue-report"), s.slug)
    }

    func testKeepsASlugAboutTheHeading() async {
        let chain = GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "revenue-report-q3")))])
        let (s, used) = await chain.suggest(for: analysis(), imageURL: img)
        XCTAssertEqual(used, "x"); XCTAssertEqual(s.slug, "revenue-report-q3")
    }

    func testDropsFillerFromTheModelsSlug() async {
        let chain = GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "revenue-report-screenshot")))])
        let (s, _) = await chain.suggest(for: analysis(), imageURL: img)
        XCTAssertEqual(s.slug, "revenue-report")
    }

    func testTraceShowsPromptAnswerAndVerdict() async {
        let lines = Lines()
        let chain = GeneratorChain(
            generators: [MockGenerator(name: "x", result: .success(.init(slug: "base-ui-projects")))],
            trace: { lines.append($0) })
        _ = await chain.suggest(for: analysis(), imageURL: img)
        let all = lines.all.joined(separator: "\n")
        XCTAssertTrue(all.contains("Main heading: Quarterly Revenue Report"), all)
        XCTAssertTrue(all.contains("base-ui-projects"), all)
        XCTAssertTrue(all.contains("rejected"), all)
        XCTAssertTrue(all.contains("keywords"), all)
        XCTAssertTrue(all.contains("x: text only, no image"), all)
    }

    func testTraceSaysWhenTheImageIsAttached() async {
        let lines = Lines()
        let gen = MockGenerator(name: "x", result: .success(.init(slug: "computer-mouse")), attachesImage: true)
        let chain = GeneratorChain(generators: [gen], trace: { lines.append($0) })
        _ = await chain.suggest(for: ImageAnalysis(recognizedText: "", labels: ["computer"], isPhoto: true), imageURL: img)
        XCTAssertTrue(lines.all.contains("x: image attached"), lines.all.joined(separator: "\n"))
    }

    func testDropsGenericWordsFromAPhotosSlug() async {
        let chain = GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "mouse-computer-device")))])
        let photo = ImageAnalysis(recognizedText: "", labels: ["computer"], isPhoto: true)
        let (s, _) = await chain.suggest(for: photo, imageURL: img)
        XCTAssertEqual(s.slug, "mouse-computer")
    }

    /// A screenshot about a device keeps the word: "device" can be the topic there.
    func testKeepsDeviceInAScreenshotsSlug() {
        XCTAssertEqual(NameCheck.dropFiller("intune-device-list"), "intune-device-list")
        XCTAssertEqual(NameCheck.dropFiller("intune-device-list", photo: true), "intune-list")
        XCTAssertEqual(NameCheck.dropFiller("device", photo: true), "device")
    }
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func append(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

final class KeywordHeadingTests: XCTestCase {
    func testKeywordFallbackStartsWithTheHeading() async throws {
        var a = ImageAnalysis(recognizedText: pageLines.map(\.text).joined(separator: "\n"), labels: [])
        a.textLines = pageLines
        let s = try await KeywordGenerator().suggest(for: a, imageURL: URL(fileURLWithPath: "/dev/null"))
        XCTAssertEqual(s.slug, "quarterly-revenue-report")
    }
}

final class GreedySamplingTests: XCTestCase {
    func testOllamaAsksForTemperatureZero() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.respond(json: #"{"response":"{\"slug\":\"a\",\"slugLocalized\":\"a\",\"keywords\":[]}"}"#)
        _ = try await OllamaGenerator(model: "m", language: .english, session: .stubbed)
            .suggest(for: ImageAnalysis(recognizedText: "Deploy", labels: []), imageURL: URL(fileURLWithPath: "/dev/null"))
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        let options = try XCTUnwrap(body["options"] as? [String: Any])
        XCTAssertEqual(options["temperature"] as? Double, 0)
    }
}

final class VisionLinesTests: XCTestCase {
    func testAnalyzerKeepsLinePositions() async throws {
        let d = TempDirectory()
        let url = FixtureImage.png(lines: ["Deploy failed", "Second line"], in: d, name: "s.png")
        let a = try await VisionAnalyzer().analyze(fileAt: url)
        XCTAssertEqual(a.textLines.count, 2)
        let first = try XCTUnwrap(a.textLines.first)
        XCTAssertTrue(first.text.localizedCaseInsensitiveContains("deploy"), first.text)
        XCTAssertGreaterThan(first.height, 0)
        XCTAssertLessThan(first.top, a.textLines[1].top, "top is measured from the top of the picture")
    }
}
