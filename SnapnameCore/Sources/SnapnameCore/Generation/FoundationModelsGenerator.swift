import Foundation
import FoundationModels

/// Languages A and B: one keyword list.
@Generable
struct GeneratedName {
    @Guide(description: Prompt.FieldDescription.slug)
    var slug: String
    @Guide(description: Prompt.FieldDescription.slugLocalized)
    var slugLocalized: String
    @Guide(description: Prompt.FieldDescription.keywords, .count(3...8))
    var keywords: [String]
}

/// Language C: English and Japanese keywords asked for separately, so the Japanese ones are not left out.
@Generable
struct GeneratedBilingualName {
    @Guide(description: Prompt.FieldDescription.slug)
    var slug: String
    @Guide(description: Prompt.FieldDescription.slugLocalized)
    var slugLocalized: String
    @Guide(description: Prompt.FieldDescription.keywordsEnglish, .count(2...4))
    var keywordsEnglish: [String]
    @Guide(description: Prompt.FieldDescription.keywordsJapanese, .maximumCount(4))
    var keywordsJapanese: [String]
}

public struct FoundationModelsGenerator: NameGenerator {
    public let name = "apple"
    private let language: NameLanguage

    public init(language: NameLanguage = .bilingual) {
        self.language = language
    }

    public static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Loads the on-device model ahead of the first request. Does nothing when the model is unavailable.
    public static func prewarm(language: NameLanguage = .bilingual) {
        guard isAvailable else { return }
        LanguageModelSession(instructions: Prompt.instructions(for: language)).prewarm()
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        guard Prompt.hasSomethingToRead(analysis) else { throw NameGeneratorError.nothingToRead }
        let session = LanguageModelSession(instructions: Prompt.instructions(for: language))
        let input = Prompt.input(for: analysis)
        // Greedy decoding: the same screen gets the same name.
        let options = GenerationOptions(samplingMode: .greedy)
        if language == .bilingual {
            let g = try await session.respond(to: input, generating: GeneratedBilingualName.self, options: options).content
            return NameSuggestion(
                slug: g.slug, slugLocalized: g.slugLocalized,
                keywords: Prompt.mergeKeywords(english: g.keywordsEnglish, japanese: g.keywordsJapanese))
        }
        let g = try await session.respond(to: input, generating: GeneratedName.self, options: options).content
        return NameSuggestion(slug: g.slug, slugLocalized: g.slugLocalized, keywords: g.keywords)
    }
}
