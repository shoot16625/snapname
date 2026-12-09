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

    /// Whether the on-device model can be shown a picture (macOS 27 and later, on models with vision).
    public static var canSeeImages: Bool {
        guard #available(macOS 27.0, *) else { return false }
        return isAvailable && SystemLanguageModel.default.capabilities.contains(.vision)
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        // A photo is shown to the model itself: it rarely has text, and what it shows is the name.
        let showImage = analysis.isPhoto && Self.canSeeImages && OllamaGenerator.isImage(imageURL)
        guard showImage || Prompt.hasSomethingToRead(analysis) else { throw NameGeneratorError.nothingToRead }
        let session = LanguageModelSession(instructions: Prompt.instructions(for: language, photo: analysis.isPhoto))
        let input = Self.prompt(Prompt.input(for: analysis), image: showImage ? imageURL : nil)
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

    private static func prompt(_ text: String, image: URL?) -> FoundationModels.Prompt {
        if #available(macOS 27.0, *), let image {
            return FoundationModels.Prompt {
                text
                Attachment(imageURL: image)
            }
        }
        return FoundationModels.Prompt(text)
    }
}
