import Foundation

/// LM Studio's local server, through its OpenAI-compatible chat completions API.
public struct LMStudioGenerator: NameGenerator {
    public let name = "lmstudio"
    private let baseURL: URL
    private let model: String
    private let sendImage: Bool
    private let language: NameLanguage
    private let session: URLSession

    public init(
        baseURL: URL = URL(string: "http://localhost:1234")!, model: String, sendImage: Bool = false,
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

    private struct Reply: Decodable {
        struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message }
        var choices: [Choice]
    }

    public func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool {
        sendImage && OllamaGenerator.isImage(imageURL)
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        let image = sendImage ? ServerImage.prepare(imageURL) : nil
        guard image != nil || Prompt.hasSomethingToRead(analysis) else { throw NameGeneratorError.nothingToRead }
        let text = Prompt.input(for: analysis)
        let userContent: Any
        if let image {
            userContent = [
                ["type": "text", "text": text],
                ["type": "image_url", "image_url": ["url": "data:\(image.mimeType);base64,\(image.data.base64EncodedString())"]],
            ]
        } else {
            userContent = text
        }
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": Prompt.instructions(for: language, photo: analysis.isPhoto)],
                ["role": "user", "content": userContent],
            ],
            "stream": false,
            // Greedy decoding: the same screen gets the same name.
            "temperature": 0,
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": "screenshot_name", "strict": true, "schema": OllamaGenerator.format(for: language, photo: analysis.isPhoto)],
            ],
        ]
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw LocalLLMError.badResponse(status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let content = reply.choices.first?.message.content,
              let suggestion = OllamaGenerator.decodeSuggestion(Data(content.utf8), language: language)
        else { throw LocalLLMError.invalidJSON }
        return suggestion
    }
}
