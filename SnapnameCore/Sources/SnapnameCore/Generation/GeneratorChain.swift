import Foundation

public struct GeneratorChain: Sendable {
    public typealias Trace = @Sendable (String) -> Void

    public let generators: [any NameGenerator]
    private let fallback: KeywordGenerator
    private let timeout: Duration
    private let trace: Trace?

    /// `trace` receives the prompt, each answer and whether it was used. Without one, it goes to stderr
    /// when the environment variable `SNAPNAME_DEBUG` is set.
    public init(
        generators: [any NameGenerator], fallback: KeywordGenerator = .init(), timeout: Duration = .seconds(4),
        trace: Trace? = nil
    ) {
        self.generators = generators
        self.fallback = fallback
        self.timeout = timeout
        self.trace = trace ?? (ProcessInfo.processInfo.environment["SNAPNAME_DEBUG"] != nil ? Self.traceToStandardError : nil)
    }

    @Sendable static func traceToStandardError(_ line: String) {
        FileHandle.standardError.write(Data(("[snapname] " + line + "\n").utf8))
    }

    /// `generators` を順に試す。時間切れは全体で 1 回。どれも使えなければ fallback。
    /// A generator's slug that is not about the screen's main heading is rejected like a failure.
    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async -> (NameSuggestion, usedGenerator: String) {
        trace?("prompt:\n" + Prompt.input(for: analysis))
        if let found = await raceWithTimeout(analysis, imageURL) { return found }
        let s = (try? await fallback.suggest(for: analysis, imageURL: imageURL)) ?? NameSuggestion(slug: "")
        let n = Self.normalized(s)
        trace?("\(fallback.name): \(n.slug) (used)")
        return (n, fallback.name)
    }

    /// Starts loading each generator's model; returns at once.
    public func prewarm() {
        for g in generators { g.prewarm() }
    }

    /// A model that looks at the image needs longer, the first time above all (about 3 s seen on device).
    static let photoTimeout: Duration = .seconds(15)

    private func raceWithTimeout(_ analysis: ImageAnalysis, _ imageURL: URL) async -> (NameSuggestion, usedGenerator: String)? {
        guard !generators.isEmpty else { return nil }
        let generators = generators, trace = trace
        let timeout = Prompt.wantsImage(analysis) ? max(timeout, Self.photoTimeout) : timeout
        let heading = ScreenHeading.find(in: analysis.textLines)
        return await withTaskGroup(of: (NameSuggestion, String)?.self) { group in
            group.addTask {
                for g in generators {
                    if Task.isCancelled { return nil }
                    if trace != nil {
                        let attached = g.attachesImage(for: analysis, imageURL: imageURL)
                        trace?("\(g.name): \(attached ? "image attached" : "text only, no image")")
                    }
                    let s: NameSuggestion
                    do { s = try await g.suggest(for: analysis, imageURL: imageURL) } catch {
                        trace?("\(g.name): failed (\(error))")
                        continue
                    }
                    var n = Self.normalized(s)
                    n.slug = NameCheck.dropFiller(n.slug, photo: analysis.isPhoto)
                    guard !n.slug.isEmpty else {
                        trace?("\(g.name): \(s.slug) rejected (empty slug)")
                        continue
                    }
                    guard NameCheck.isSpecific(n.slug, heading: heading) else {
                        trace?("\(g.name): \(n.slug) rejected (shares no word with the main heading)")
                        continue
                    }
                    trace?("\(g.name): \(n.slug) (used) keywords: \(n.keywords.joined(separator: ", "))")
                    return (n, g.name)
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            if first == nil { trace?("no generator answer was used (failed, rejected or timed out)") }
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

public enum Provider: String, Codable, Sendable, CaseIterable { case apple, ollama, lmstudio, keywords }

public struct ProviderSettings: Codable, Sendable, Equatable {
    public var provider: Provider
    public var ollamaURL: URL
    public var ollamaModel: String
    /// Whether a local server (Ollama or LM Studio) also gets the image. The key keeps its old name.
    public var ollamaSendImage: Bool
    public var lmStudioURL: URL
    public var lmStudioModel: String
    public var timeoutSeconds: Double

    public init(provider: Provider = .apple, ollamaURL: URL = URL(string: "http://localhost:11434")!,
                ollamaModel: String = "qwen3:4b", ollamaSendImage: Bool = false,
                lmStudioURL: URL = URL(string: "http://localhost:1234")!, lmStudioModel: String = "qwen/qwen3-4b",
                timeoutSeconds: Double = 4) {
        self.provider = provider
        self.ollamaURL = ollamaURL
        self.ollamaModel = ollamaModel
        self.ollamaSendImage = ollamaSendImage
        self.lmStudioURL = lmStudioURL
        self.lmStudioModel = lmStudioModel
        self.timeoutSeconds = timeoutSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case provider, ollamaURL, ollamaModel, ollamaSendImage, lmStudioURL, lmStudioModel, timeoutSeconds
    }

    /// A missing field takes its default, so settings saved by an older version keep the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ProviderSettings()
        provider = try c.decodeIfPresent(Provider.self, forKey: .provider) ?? d.provider
        ollamaURL = try c.decodeIfPresent(URL.self, forKey: .ollamaURL) ?? d.ollamaURL
        ollamaModel = try c.decodeIfPresent(String.self, forKey: .ollamaModel) ?? d.ollamaModel
        ollamaSendImage = try c.decodeIfPresent(Bool.self, forKey: .ollamaSendImage) ?? d.ollamaSendImage
        lmStudioURL = try c.decodeIfPresent(URL.self, forKey: .lmStudioURL) ?? d.lmStudioURL
        lmStudioModel = try c.decodeIfPresent(String.self, forKey: .lmStudioModel) ?? d.lmStudioModel
        timeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? d.timeoutSeconds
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
        case .lmstudio:
            generators = [LMStudioGenerator(
                baseURL: s.lmStudioURL, model: s.lmStudioModel, sendImage: s.ollamaSendImage, language: language)]
        case .apple:
            generators = FoundationModelsGenerator.isAvailable ? [FoundationModelsGenerator(language: language)] : []
        case .keywords:
            generators = []
        }
        return GeneratorChain(generators: generators, timeout: .seconds(timeoutSeconds))
    }
}
