import XCTest
@testable import SnapnameCore

final class OllamaGeneratorTests: XCTestCase {
    var dir: TempDirectory!
    var pngURL: URL!
    let analysis = ImageAnalysis(recognizedText: "Deploy error", labels: [], appName: nil)
    let okJSON = #"{"response":"{\"slug\":\"deploy-error\",\"slugLocalized\":\"デプロイ\",\"keywords\":[\"deploy\"]}"}"#

    override func setUp() {
        StubURLProtocol.reset()
        dir = TempDirectory()
        pngURL = FixtureImage.png(lines: ["Deploy error"], in: dir, name: "a.png")
    }

    func testOllamaSendsPromptWithoutImageByDefault() async throws {
        StubURLProtocol.respond(json: okJSON)
        let s = try await OllamaGenerator(model: "m", language: .localized, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.slug, "deploy-error")
        XCTAssertEqual(s.slugLocalized, "デプロイ")
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        XCTAssertNil(body["images"]); XCTAssertEqual(body["stream"] as? Bool, false); XCTAssertNotNil(body["format"])
        XCTAssertEqual(body["model"] as? String, "m")
        XCTAssertEqual(body["think"] as? Bool, false)
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/api/generate")
        XCTAssertEqual(StubURLProtocol.lastRequest?.httpMethod, "POST")
        let format = try XCTUnwrap(body["format"] as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(format["required"] as? [String])), ["slug", "slugLocalized", "keywords"])
    }

    // MARK: Language C: English and Japanese keywords asked for separately

    func testBilingualAsksForTwoKeywordLists() async throws {
        StubURLProtocol.respond(json: bilingualJSON(english: #"["deploy","error"]"#, japanese: #"["デプロイ"]"#))
        _ = try await OllamaGenerator(model: "m", language: .bilingual, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        let format = try XCTUnwrap(body["format"] as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(format["required"] as? [String])), ["slug", "slugLocalized", "keywordsEnglish", "keywordsJapanese"])
        XCTAssertEqual(body["system"] as? String, Prompt.instructions(for: .bilingual))
        let properties = try XCTUnwrap(format["properties"] as? [String: [String: Any]])
        XCTAssertEqual(properties["slug"]?["description"] as? String, Prompt.FieldDescription.slug)
        XCTAssertEqual(properties["keywordsJapanese"]?["description"] as? String, Prompt.FieldDescription.keywordsJapanese)
    }

    func testBilingualMergesBothKeywordLists() async throws {
        StubURLProtocol.respond(json: bilingualJSON(english: #"["deploy","error","Slack"]"#, japanese: #"["デプロイ","エラー","slack"]"#))
        let s = try await OllamaGenerator(model: "m", language: .bilingual, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.slug, "deploy-error")
        XCTAssertEqual(s.keywords, ["deploy", "デプロイ", "error", "エラー", "Slack"])
    }

    func testBilingualKeepsEnglishWhenJapaneseIsEmptyOrMissing() async throws {
        StubURLProtocol.respond(json: bilingualJSON(english: #"["deploy","error"]"#, japanese: "[]"))
        var s = try await OllamaGenerator(model: "m", language: .bilingual, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.keywords, ["deploy", "error"])
        StubURLProtocol.respond(json: #"{"response":"{\"slug\":\"deploy-error\",\"slugLocalized\":\"デプロイ\",\"keywordsEnglish\":[\"deploy\"]}"}"#)
        s = try await OllamaGenerator(model: "m", language: .bilingual, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.keywords, ["deploy"])
    }

    func testEnglishOnlyAsksForOneKeywordList() async throws {
        StubURLProtocol.respond(json: okJSON)
        let s = try await OllamaGenerator(model: "m", language: .english, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.keywords, ["deploy"])
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        let format = try XCTUnwrap(body["format"] as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(format["required"] as? [String])), ["slug", "slugLocalized", "keywords"])
        XCTAssertEqual(body["system"] as? String, Prompt.instructions(for: .english))
    }

    func testTextOnlyOllamaRefusesToGuessFromNothing() async {
        StubURLProtocol.respond(json: okJSON)
        let empty = ImageAnalysis(recognizedText: "", labels: [])
        do {
            _ = try await OllamaGenerator(model: "m", session: .stubbed).suggest(for: empty, imageURL: pngURL)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NameGeneratorError, .nothingToRead)
        }
        XCTAssertNil(StubURLProtocol.lastJSONBody)
    }

    func testOllamaWithImageStillNamesTextlessImages() async throws {
        StubURLProtocol.respond(json: okJSON)
        let empty = ImageAnalysis(recognizedText: "", labels: [])
        let s = try await OllamaGenerator(model: "m", sendImage: true, language: .localized, session: .stubbed)
            .suggest(for: empty, imageURL: pngURL)
        XCTAssertEqual(s.slug, "deploy-error")
    }

    private func bilingualJSON(english: String, japanese: String) -> String {
        let inner = #"{"slug":"deploy-error","slugLocalized":"デプロイ","keywordsEnglish":\#(english),"keywordsJapanese":\#(japanese)}"#
        let escaped = inner.replacingOccurrences(of: "\"", with: "\\\"")
        return #"{"response":"\#(escaped)"}"#
    }

    func testOllamaSendsImageWhenEnabled() async throws {
        StubURLProtocol.respond(json: okJSON)
        _ = try await OllamaGenerator(model: "m", sendImage: true, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        let images = try XCTUnwrap(body["images"] as? [String])
        XCTAssertEqual(images.count, 1)
        XCTAssertEqual(Data(base64Encoded: images[0]), try Data(contentsOf: pngURL))
    }

    func testOllamaNeverSendsVideo() async throws {
        StubURLProtocol.respond(json: okJSON)
        let mov = dir.url.appendingPathComponent("v.mov")
        try Data([0, 1, 2]).write(to: mov)
        _ = try await OllamaGenerator(model: "m", sendImage: true, session: .stubbed).suggest(for: analysis, imageURL: mov)
        XCTAssertNil(try XCTUnwrap(StubURLProtocol.lastJSONBody)["images"])
    }

    func testOllamaRejectsNonJSONResponse() async {
        StubURLProtocol.respond(json: #"{"response":"hello"}"#)
        do {
            _ = try await OllamaGenerator(model: "m", session: .stubbed).suggest(for: analysis, imageURL: pngURL)
            XCTFail("should throw")
        } catch let e as OllamaError { XCTAssertEqual(e, .invalidJSON) }
        catch { XCTFail("\(error)") }
    }

    func testOllamaRejectsHTTPError() async {
        StubURLProtocol.respond(json: "{}", status: 500)
        do {
            _ = try await OllamaGenerator(model: "m", session: .stubbed).suggest(for: analysis, imageURL: pngURL)
            XCTFail("should throw")
        } catch let e as OllamaError { XCTAssertEqual(e, .badResponse(500)) }
        catch { XCTFail("\(error)") }
    }

    func testOllamaIsRemote() {
        XCTAssertFalse(OllamaGenerator(model: "m").isRemote)
        XCTAssertFalse(OllamaGenerator(baseURL: URL(string: "http://[::1]:11434")!, model: "m").isRemote)
        XCTAssertTrue(OllamaGenerator(baseURL: URL(string: "http://192.168.0.5:11434")!, model: "m").isRemote)
    }
}
