import XCTest
@testable import SnapnameCore

final class SnapnamerTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    // 2026-12-08 14:32:10 JST
    private var date: Date {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 8; c.hour = 14; c.minute = 32; c.second = 10
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tokyo
        return cal.date(from: c)!
    }

    private func snapnamer(slug: String, keywords: [String] = [], text: String = "") -> Snapnamer {
        let gen = MockGenerator(name: "mock", result: .success(NameSuggestion(slug: slug, keywords: keywords)))
        return Snapnamer(
            analyzer: StubAnalyzer(analysis: ImageAnalysis(recognizedText: text, labels: [])),
            chain: GeneratorChain(generators: [gen]), options: .init(), timeZone: tokyo)
    }

    func testProcessRenamesTagsAndMarks() async throws {
        let d = TempDirectory(); let src = d.touch("スクリーンショット 2026-12-08 14.32.10.png")
        let rec = try await snapnamer(slug: "slack-deploy-error", keywords: ["slack", "エラー"])
            .process(fileAt: src, appName: "Slack", capturedAt: date)
        XCTAssertEqual(rec.renamedURL.lastPathComponent, "2026-12-08_1432_slack-deploy-error.png")
        XCTAssertEqual(rec.addedTags, ["slack", "エラー"])
        XCTAssertTrue(FileTagger.isProcessed(rec.renamedURL))
        XCTAssertEqual(rec.originalURL, src)
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path))
    }

    func testProcessSkipsAlreadyProcessed() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        try FileTagger.markProcessed(src)
        await XCTAssertThrowsErrorAsync(try await snapnamer(slug: "x-y").process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertEqual($0 as? SnapnameError, .alreadyProcessed)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), ["a.png"])
    }

    func testProcessForceReprocesses() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        try FileTagger.markProcessed(src)
        let rec = try await snapnamer(slug: "x-y").process(fileAt: src, appName: nil, capturedAt: date, force: true)
        XCTAssertEqual(rec.renamedURL.lastPathComponent, "2026-12-08_1432_x-y.png")
        XCTAssertTrue(FileTagger.isProcessed(rec.renamedURL))
    }

    func testProcessMapsAnalyzerErrorToFileMissingWhenFileVanished() async throws {
        struct Boom: Error {}
        let d = TempDirectory(); let src = d.touch("a.png")
        let analyzer = StubAnalyzer(onAnalyze: { try? FileManager.default.removeItem(at: src) }, error: Boom())
        let s = Snapnamer(analyzer: analyzer, chain: GeneratorChain(generators: []), options: .init(), timeZone: tokyo)
        await XCTAssertThrowsErrorAsync(try await s.process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertEqual($0 as? SnapnameError, .fileMissing)
        }
    }

    func testAnalyzerErrorPassesThroughWhenFileStillExists() async throws {
        struct Boom: Error {}
        let d = TempDirectory(); let src = d.touch("a.png")
        let s = Snapnamer(analyzer: StubAnalyzer(error: Boom()), chain: GeneratorChain(generators: []), options: .init(), timeZone: tokyo)
        await XCTAssertThrowsErrorAsync(try await s.process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertTrue($0 is Boom)
        }
    }

    func testProcessThrowsNoNameWhenNothingFits() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let s = Snapnamer(
            analyzer: StubAnalyzer(analysis: ImageAnalysis(recognizedText: "Invoice total", labels: [])),
            chain: GeneratorChain(generators: [MockGenerator(name: "mock", result: .success(NameSuggestion(slug: "x-y")))]),
            options: .init(maxLength: 5), timeZone: tokyo)
        await XCTAssertThrowsErrorAsync(try await s.process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertEqual($0 as? SnapnameError, .noName)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), ["a.png"])
        XCTAssertFalse(FileTagger.isProcessed(src))
    }

    func testRenameFailureLeavesSourceUnmarked() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let base = "2026-12-08_1432_x-y"
        d.touch("\(base).png")
        for n in 2...99 { d.touch("\(base)-\(n).png") }
        await XCTAssertThrowsErrorAsync(try await snapnamer(slug: "x-y").process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertEqual($0 as? RenameError, .exhausted)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path))
        XCTAssertFalse(FileTagger.isProcessed(src))
    }

    func testProcessSkipsVanishedFile() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let analyzer = StubAnalyzer(onAnalyze: { try? FileManager.default.removeItem(at: src) })
        let s = Snapnamer(analyzer: analyzer, chain: GeneratorChain(generators: []), options: .init(), timeZone: tokyo)
        await XCTAssertThrowsErrorAsync(try await s.process(fileAt: src, appName: nil, capturedAt: date)) {
            XCTAssertEqual($0 as? SnapnameError, .fileMissing)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), [])
    }

    func testProcessFallsBackWhenGeneratorGivesEmpty() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let rec = try await snapnamer(slug: "", text: "Invoice total")
            .process(fileAt: src, appName: nil, capturedAt: date)
        XCTAssertTrue(rec.renamedURL.lastPathComponent.contains("invoice-total"), rec.renamedURL.lastPathComponent)
    }

    func testPlanDoesNotTouchFile() async throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let plan = try await snapnamer(slug: "x-y", keywords: ["k"]).plan(fileAt: src, appName: nil, capturedAt: date)
        XCTAssertEqual(plan.fileName, "2026-12-08_1432_x-y.png")
        XCTAssertEqual(plan.baseName, "2026-12-08_1432_x-y")
        XCTAssertEqual(plan.pathExtension, "png")
        XCTAssertEqual(plan.tags, ["k"])
        XCTAssertEqual(plan.usedGenerator, "mock")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), ["a.png"])
        XCTAssertFalse(FileTagger.isProcessed(src))
    }

    func testPlanThrowsFileMissing() async throws {
        let d = TempDirectory()
        await XCTAssertThrowsErrorAsync(try await snapnamer(slug: "x").plan(fileAt: d.url.appendingPathComponent("no.png"), appName: nil)) {
            XCTAssertEqual($0 as? SnapnameError, .fileMissing)
        }
    }
}
