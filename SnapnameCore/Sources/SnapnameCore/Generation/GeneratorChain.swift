import Foundation

public struct GeneratorChain: Sendable {
    public let generators: [any NameGenerator]
    private let fallback: KeywordGenerator
    private let timeout: Duration

    public init(generators: [any NameGenerator], fallback: KeywordGenerator = .init(), timeout: Duration = .seconds(4)) {
        self.generators = generators
        self.fallback = fallback
        self.timeout = timeout
    }

    /// `generators` を順に試す。時間切れは全体で 1 回。どれも使えなければ fallback。
    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async -> (NameSuggestion, usedGenerator: String) {
        if let found = await raceWithTimeout(analysis, imageURL) { return found }
        let s = (try? await fallback.suggest(for: analysis, imageURL: imageURL)) ?? NameSuggestion(slug: "")
        return (Self.normalized(s), fallback.name)
    }

    private func raceWithTimeout(_ analysis: ImageAnalysis, _ imageURL: URL) async -> (NameSuggestion, usedGenerator: String)? {
        guard !generators.isEmpty else { return nil }
        let generators = generators, timeout = timeout
        return await withTaskGroup(of: (NameSuggestion, String)?.self) { group in
            group.addTask {
                for g in generators {
                    if Task.isCancelled { return nil }
                    guard let s = try? await g.suggest(for: analysis, imageURL: imageURL) else { continue }
                    let n = Self.normalized(s)
                    if !n.slug.isEmpty { return (n, g.name) }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func normalized(_ s: NameSuggestion) -> NameSuggestion {
        var s = s
        s.slug = Slug.ascii(s.slug)
        return s
    }
}

public enum Provider: String, Codable, Sendable, CaseIterable { case apple, ollama, keywords }

public struct ProviderSettings: Codable, Sendable, Equatable {
    public var provider: Provider
    public var ollamaURL: URL
    public var ollamaModel: String
    public var ollamaSendImage: Bool
    public var timeoutSeconds: Double

    public init(provider: Provider = .apple, ollamaURL: URL = URL(string: "http://localhost:11434")!,
                ollamaModel: String = "qwen3:4b", ollamaSendImage: Bool = false, timeoutSeconds: Double = 4) {
        self.provider = provider
        self.ollamaURL = ollamaURL
        self.ollamaModel = ollamaModel
        self.ollamaSendImage = ollamaSendImage
        self.timeoutSeconds = timeoutSeconds
    }
}

extension GeneratorChain {
    static let maxTimeoutSeconds: Double = 120

    /// `language` decides which keywords the model is asked for (language C asks for English and Japanese separately).
    public static func make(_ s: ProviderSettings, language: NameLanguage) -> GeneratorChain {
        // Duration.seconds traps on NaN/infinity; fall back to the default for unusable values.
        let timeoutSeconds = s.timeoutSeconds.isFinite && s.timeoutSeconds > 0
            ? min(s.timeoutSeconds, maxTimeoutSeconds) : ProviderSettings().timeoutSeconds
        let generators: [any NameGenerator]
        switch s.provider {
        case .ollama:
            generators = [OllamaGenerator(
                baseURL: s.ollamaURL, model: s.ollamaModel, sendImage: s.ollamaSendImage, language: language)]
        case .apple:
            generators = FoundationModelsGenerator.isAvailable ? [FoundationModelsGenerator(language: language)] : []
        case .keywords:
            generators = []
        }
        return GeneratorChain(generators: generators, timeout: .seconds(timeoutSeconds))
    }
}
