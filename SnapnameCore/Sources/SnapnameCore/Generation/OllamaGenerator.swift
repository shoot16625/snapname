import Foundation
import UniformTypeIdentifiers

public enum OllamaError: Error, Equatable {
    case badResponse(Int)
    case invalidJSON
}

public struct OllamaGenerator: NameGenerator {
    public let name = "ollama"
    private let baseURL: URL
    private let model: String
    private let sendImage: Bool
    private let session: URLSession

    public init(baseURL: URL = URL(string: "http://localhost:11434")!, model: String, sendImage: Bool = false, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.model = model
        self.sendImage = sendImage
        self.session = session
    }

    /// localhost 以外へ送る設定か（設定画面の警告用）。
    public var isRemote: Bool {
        guard let host = baseURL.host?.lowercased() else { return true }
        return !["localhost", "127.0.0.1", "::1"].contains(host)
    }

    static var format: [String: Any] { [
        "type": "object",
        "properties": [
            "slug": ["type": "string"],
            "slugLocalized": ["type": "string"],
            "keywords": ["type": "array", "items": ["type": "string"]],
        ],
        "required": ["slug", "slugLocalized", "keywords"],
    ] }

    private struct Reply: Decodable { var response: String }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        var body: [String: Any] = [
            "model": model,
            "system": Prompt.instructions,
            "prompt": Prompt.input(for: analysis),
            "stream": false,
            "think": false,
            "format": Self.format,
        ]
        if sendImage, Self.isImage(imageURL), let data = try? Data(contentsOf: imageURL) {
            body["images"] = [data.base64EncodedString()]
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw OllamaError.badResponse(status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let suggestion = try? JSONDecoder().decode(NameSuggestion.self, from: Data(reply.response.utf8))
        else { throw OllamaError.invalidJSON }
        return suggestion
    }

    private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }
}
