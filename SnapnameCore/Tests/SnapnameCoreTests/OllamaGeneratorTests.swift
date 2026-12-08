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
        let s = try await OllamaGenerator(model: "m", session: .stubbed).suggest(for: analysis, imageURL: pngURL)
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
