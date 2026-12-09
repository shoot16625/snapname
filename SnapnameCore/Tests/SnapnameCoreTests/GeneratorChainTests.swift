import XCTest
@testable import SnapnameCore

final class GeneratorChainTests: XCTestCase {
    // Enough text to be named from the text, so it gets the plain timeout (a sparse one is shown to the model).
    let a = ImageAnalysis(recognizedText: "Deploy error in #release: staging build failed on main", labels: [], appName: "Slack")
    let img = URL(fileURLWithPath: "/dev/null")
    struct Boom: Error {}

    func testChainUsesFirstSuccess() async {
        let (s, used) = await GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "From X", slugLocalized: nil, keywords: [])))]).suggest(for: a, imageURL: img)
        XCTAssertEqual(s.slug, "from-x"); XCTAssertEqual(used, "x")
    }

    func testChainFallsBackOnError() async {
        let (_, used) = await GeneratorChain(generators: [MockGenerator(name: "x", result: .failure(Boom()))]).suggest(for: a, imageURL: img)
        XCTAssertEqual(used, "keywords")
    }

    func testChainTriesNextAfterError() async {
        let (s, used) = await GeneratorChain(generators: [
            MockGenerator(name: "x", result: .failure(Boom())),
            MockGenerator(name: "y", result: .success(.init(slug: "ok-name"))),
        ]).suggest(for: a, imageURL: img)
        XCTAssertEqual(used, "y"); XCTAssertEqual(s.slug, "ok-name")
    }

    func testChainFallsBackOnTimeout() async {
        let start = ContinuousClock.now
        let (_, used) = await GeneratorChain(
            generators: [MockGenerator(name: "slow", result: .success(.init(slug: "late", slugLocalized: nil, keywords: [])), delay: .seconds(10))],
            timeout: .milliseconds(300)).suggest(for: a, imageURL: img)
        XCTAssertEqual(used, "keywords"); XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
    }

    func testChainTimeoutIsOneBudgetForAllGenerators() async {
        let slow = MockGenerator(name: "slow", result: .failure(Boom()), delay: .milliseconds(400))
        let start = ContinuousClock.now
        let (_, used) = await GeneratorChain(generators: [slow, slow, slow], timeout: .milliseconds(600)).suggest(for: a, imageURL: img)
        XCTAssertEqual(used, "keywords"); XCTAssertLessThan(ContinuousClock.now - start, .seconds(1.1))
    }

    func testChainSkipsEmptySlug() async {
        let (_, used) = await GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "🎉")))]).suggest(for: a, imageURL: img)
        XCTAssertEqual(used, "keywords")
    }

    func testMakeSurvivesNonPositiveOrNonFiniteTimeout() async {
        for bad in [Double.nan, -1, 0, .infinity] {
            let chain = GeneratorChain.make(.init(provider: .keywords, timeoutSeconds: bad), language: .bilingual)
            let (s, used) = await chain.suggest(for: a, imageURL: img)
            XCTAssertFalse(s.slug.isEmpty, "\(bad)"); XCTAssertEqual(used, "keywords")
        }
    }

    func testMakeKeywordsProviderHasNoGenerators() { XCTAssertTrue(GeneratorChain.make(.init(provider: .keywords), language: .bilingual).generators.isEmpty) }

    func testMakeOllamaProvider() {
        let c = GeneratorChain.make(.init(provider: .ollama), language: .bilingual)
        XCTAssertEqual(c.generators.map(\.name), ["ollama"])
    }

    func testSettingsDefaultsAndCodable() throws {
        let s = ProviderSettings()
        XCTAssertEqual(s.provider, .apple); XCTAssertEqual(s.timeoutSeconds, 4); XCTAssertFalse(s.ollamaSendImage)
        let back = try JSONDecoder().decode(ProviderSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testFoundationModelsLive() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SNAPNAME_LIVE"] == "1" && FoundationModelsGenerator.isAvailable)
        let s = try await FoundationModelsGenerator().suggest(for: a, imageURL: img)
        XCTAssertFalse(Slug.ascii(s.slug).isEmpty)
    }

    func testHugeTimeoutIsCapped() async {
        var s = ProviderSettings(provider: .keywords); s.timeoutSeconds = 1e30
        let (n, used) = await GeneratorChain.make(s, language: .bilingual).suggest(for: a, imageURL: img)
        XCTAssertFalse(n.slug.isEmpty); XCTAssertEqual(used, "keywords")
    }
}
