import Foundation
import UniformTypeIdentifiers

/// Errors from a local LLM server (Ollama or LM Studio).
public enum LocalLLMError: Error, Equatable {
    case badResponse(Int)
    case invalidJSON
}

public typealias OllamaError = LocalLLMError

/// Whether a server URL points somewhere other than this Mac (for the "text leaves this Mac" warning).
func isRemoteHost(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased() else { return true }
    return !["localhost", "127.0.0.1", "::1"].contains(host)
}

public struct OllamaGenerator: NameGenerator {
    public let name = "ollama"
    private let baseURL: URL
    private let model: String
    private let sendImage: Bool
    private let language: NameLanguage
    private let session: URLSession

    public init(
        baseURL: URL = URL(string: "http://localhost:11434")!, model: String, sendImage: Bool = false,
        language: NameLanguage = .bilingual, session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.model = model
        self.sendImage = sendImage
        self.language = language
        self.session = session
    }

    /// localhost 以外へ送る設定か（設定画面の警告用）。
    public var isRemote: Bool { isRemoteHost(baseURL) }

    /// The JSON shape asked for. Language C asks for English and Japanese keywords separately.
    static func format(for language: NameLanguage, photo: Bool = false) -> [String: Any] {
        let keywordFields = language == .bilingual ? ["keywordsEnglish", "keywordsJapanese"] : ["keywords"]
        let descriptions = [
            "keywords": Prompt.FieldDescription.keywords, "keywordsEnglish": Prompt.FieldDescription.keywordsEnglish,
            "keywordsJapanese": Prompt.FieldDescription.keywordsJapanese,
        ]
        var properties: [String: Any] = [
            "slug": ["type": "string", "description": photo ? Prompt.FieldDescription.photoSlug : Prompt.FieldDescription.slug],
            "slugLocalized": [
                "type": "string",
                "description": photo ? Prompt.FieldDescription.photoSlugLocalized : Prompt.FieldDescription.slugLocalized,
            ],
        ]
        for field in keywordFields {
            properties[field] = ["type": "array", "items": ["type": "string"], "description": descriptions[field] ?? ""]
        }
        return ["type": "object", "properties": properties, "required": ["slug", "slugLocalized"] + keywordFields]
    }

    private struct Reply: Decodable { var response: String }

    /// Language C's reply. A missing keyword list counts as empty, so an empty Japanese list never fails.
    private struct BilingualReply: Decodable {
        var slug: String
        var slugLocalized: String?
        var keywordsEnglish: [String]?
        var keywordsJapanese: [String]?
    }

    static func decodeSuggestion(_ json: Data, language: NameLanguage) -> NameSuggestion? {
        guard language == .bilingual else { return try? JSONDecoder().decode(NameSuggestion.self, from: json) }
        guard let r = try? JSONDecoder().decode(BilingualReply.self, from: json) else { return nil }
        return NameSuggestion(
            slug: r.slug, slugLocalized: r.slugLocalized,
            keywords: Prompt.mergeKeywords(english: r.keywordsEnglish ?? [], japanese: r.keywordsJapanese ?? []))
    }

    public func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool {
        sendImage && Self.isImage(imageURL)
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        let image = sendImage ? ServerImage.prepare(imageURL) : nil
        guard image != nil || Prompt.hasSomethingToRead(analysis) else { throw NameGeneratorError.nothingToRead }
        var body: [String: Any] = [
            "model": model,
            "system": Prompt.instructions(for: language, photo: analysis.isPhoto),
            "prompt": Prompt.input(for: analysis),
            "stream": false,
            "think": false,
            // Greedy decoding: the same screen gets the same name.
            "options": ["temperature": 0],
            "format": Self.format(for: language, photo: analysis.isPhoto),
        ]
        if let image { body["images"] = [image.data.base64EncodedString()] }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw OllamaError.badResponse(status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let suggestion = Self.decodeSuggestion(Data(reply.response.utf8), language: language)
        else { throw OllamaError.invalidJSON }
        return suggestion
    }

    static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }
}
