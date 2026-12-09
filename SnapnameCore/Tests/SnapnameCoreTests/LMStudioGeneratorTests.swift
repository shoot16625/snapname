import XCTest
@testable import SnapnameCore

final class LMStudioGeneratorTests: XCTestCase {
    var dir: TempDirectory!
    var pngURL: URL!
    let analysis = ImageAnalysis(recognizedText: "Deploy error", labels: [], appName: nil)

    override func setUp() {
        StubURLProtocol.reset()
        dir = TempDirectory()
        pngURL = FixtureImage.png(lines: ["Deploy error"], in: dir, name: "a.png")
    }

    /// An OpenAI-style chat completion whose message content is `inner` (a JSON object as text).
    private func reply(_ inner: String) -> String {
        let escaped = inner.replacingOccurrences(of: "\"", with: "\\\"")
        return #"{"choices":[{"index":0,"message":{"role":"assistant","content":"\#(escaped)"}}]}"#
    }

    private let okInner = #"{"slug":"deploy-error","slugLocalized":"デプロイ","keywords":["deploy"]}"#

    func testPostsChatCompletionWithSchemaAndGreedySampling() async throws {
        StubURLProtocol.respond(json: reply(okInner))
        let s = try await LMStudioGenerator(model: "qwen/qwen3-4b", language: .localized, session: .stubbed)
            .suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.slug, "deploy-error")
        XCTAssertEqual(s.slugLocalized, "デプロイ")
        XCTAssertEqual(s.keywords, ["deploy"])

        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "http://localhost:1234/v1/chat/completions")
        XCTAssertEqual(StubURLProtocol.lastRequest?.httpMethod, "POST")
        let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
        XCTAssertEqual(body["model"] as? String, "qwen/qwen3-4b")
        XCTAssertEqual(body["temperature"] as? Double, 0)
        XCTAssertEqual(body["stream"] as? Bool, false)

        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user"])
        XCTAssertEqual(messages[0]["content"] as? String, Prompt.instructions(for: .localized))
        XCTAssertEqual(messages[1]["content"] as? String, Prompt.input(for: analysis))

        let format = try XCTUnwrap(body["response_format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let jsonSchema = try XCTUnwrap(format["json_schema"] as? [String: Any])
        let schema = try XCTUnwrap(jsonSchema["schema"] as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(schema["required"] as? [String])), ["slug", "slugLocalized", "keywords"])
    }

    func testBilingualMergesBothKeywordLists() async throws {
        let inner = #"{"slug":"deploy-error","slugLocalized":"デプロイ","keywordsEnglish":["deploy","error"],"keywordsJapanese":["デプロイ"]}"#
        StubURLProtocol.respond(json: reply(inner))
        let s = try await LMStudioGenerator(model: "m", language: .bilingual, session: .stubbed)
            .suggest(for: analysis, imageURL: pngURL)
        XCTAssertEqual(s.keywords, ["deploy", "デプロイ", "error"])
    }

    func testSendsImageAsDataURLWhenEnabled() async throws {
        StubURLProtocol.respond(json: reply(okInner))
        _ = try await LMStudioGenerator(model: "m", sendImage: true, session: .stubbed).suggest(for: analysis, imageURL: pngURL)
        let messages = try XCTUnwrap(StubURLProtocol.lastJSONBody?["messages"] as? [[String: Any]])
        let parts = try XCTUnwrap(messages[1]["content"] as? [[String: Any]])
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["text", "image_url"])
        XCTAssertEqual(parts[0]["text"] as? String, Prompt.input(for: analysis))
        let url = try XCTUnwrap((parts[1]["image_url"] as? [String: Any])?["url"] as? String)
        let prefix = "data:image/png;base64,"
        XCTAssertTrue(url.hasPrefix(prefix))
        XCTAssertEqual(Data(base64Encoded: String(url.dropFirst(prefix.count))), try Data(contentsOf: pngURL))
    }

    func testNeverSendsVideo() async throws {
        StubURLProtocol.respond(json: reply(okInner))
        let mov = dir.url.appendingPathComponent("v.mov")
        try Data([0, 1, 2]).write(to: mov)
        _ = try await LMStudioGenerator(model: "m", sendImage: true, session: .stubbed).suggest(for: analysis, imageURL: mov)
        let messages = try XCTUnwrap(StubURLProtocol.lastJSONBody?["messages"] as? [[String: Any]])
        XCTAssertTrue(messages[1]["content"] is String)
    }

    func testRefusesToGuessFromNothingWithoutImage() async {
        let empty = ImageAnalysis(recognizedText: "", labels: [])
        do {
            _ = try await LMStudioGenerator(model: "m", session: .stubbed).suggest(for: empty, imageURL: pngURL)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NameGeneratorError, .nothingToRead)
        }
        XCTAssertNil(StubURLProtocol.lastJSONBody)
    }

    func testRejectsHTTPError() async {
        StubURLProtocol.respond(json: "{}", status: 404)
        do {
            _ = try await LMStudioGenerator(model: "m", session: .stubbed).suggest(for: analysis, imageURL: pngURL)
            XCTFail("should throw")
        } catch let e as LocalLLMError { XCTAssertEqual(e, .badResponse(404)) }
        catch { XCTFail("\(error)") }
    }

    func testRejectsNonJSONContent() async {
        StubURLProtocol.respond(json: reply("hello"))
        do {
            _ = try await LMStudioGenerator(model: "m", session: .stubbed).suggest(for: analysis, imageURL: pngURL)
            XCTFail("should throw")
        } catch let e as LocalLLMError { XCTAssertEqual(e, .invalidJSON) }
        catch { XCTFail("\(error)") }
    }

    func testIsRemote() {
        XCTAssertFalse(LMStudioGenerator(model: "m").isRemote)
        XCTAssertTrue(LMStudioGenerator(baseURL: URL(string: "http://192.168.0.5:1234")!, model: "m").isRemote)
    }
}

final class LMStudioSettingsTests: XCTestCase {
    func testDefaults() {
        let s = ProviderSettings()
        XCTAssertEqual(s.lmStudioURL.absoluteString, "http://localhost:1234")
        XCTAssertFalse(s.lmStudioModel.isEmpty)
    }

    func testMakeLMStudioProvider() {
        let c = GeneratorChain.make(.init(provider: .lmstudio), language: .bilingual)
        XCTAssertEqual(c.generators.map(\.name), ["lmstudio"])
    }

    /// Settings saved before LM Studio existed keep the user's Ollama choice.
    func testOldSettingsWithoutLMStudioFieldsStillLoad() throws {
        let json = #"{"provider":"ollama","ollamaURL":"http://192.168.0.5:11434","ollamaModel":"gemma3","ollamaSendImage":true,"timeoutSeconds":10}"#
        let s = try JSONDecoder().decode(ProviderSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.provider, .ollama)
        XCTAssertEqual(s.ollamaURL.absoluteString, "http://192.168.0.5:11434")
        XCTAssertEqual(s.ollamaModel, "gemma3")
        XCTAssertTrue(s.ollamaSendImage)
        XCTAssertEqual(s.timeoutSeconds, 10)
        XCTAssertEqual(s.lmStudioURL, ProviderSettings().lmStudioURL)
        XCTAssertEqual(s.lmStudioModel, ProviderSettings().lmStudioModel)
    }

    func testRoundTrip() throws {
        var s = ProviderSettings(provider: .lmstudio)
        s.lmStudioURL = URL(string: "http://localhost:4321")!
        s.lmStudioModel = "google/gemma-3-4b"
        XCTAssertEqual(try JSONDecoder().decode(ProviderSettings.self, from: JSONEncoder().encode(s)), s)
    }
}
