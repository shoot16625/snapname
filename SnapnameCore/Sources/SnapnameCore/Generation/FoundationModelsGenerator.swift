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

/// A camera photo, languages A and B: the slug is described as what the photo shows, not a product or title.
@Generable
struct GeneratedPhotoName {
    @Guide(description: Prompt.FieldDescription.photoSlug)
    var slug: String
    @Guide(description: Prompt.FieldDescription.photoSlugLocalized)
    var slugLocalized: String
    @Guide(description: Prompt.FieldDescription.keywords, .count(3...8))
    var keywords: [String]
}

/// A camera photo, language C.
@Generable
struct GeneratedBilingualPhotoName {
    @Guide(description: Prompt.FieldDescription.photoSlug)
    var slug: String
    @Guide(description: Prompt.FieldDescription.photoSlugLocalized)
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

    /// The system unloads the model after a while unused, and loading it again can take longer than the timeout
    /// (a screenshot then got the keyword fallback's name), so each new capture loads it while its file is read.
    public func prewarm() {
        Self.prewarm(language: language)
    }

    /// Whether the on-device model can be shown a picture (macOS 27 and later, on models with vision).
    public static var canSeeImages: Bool {
        guard #available(macOS 27.0, *) else { return false }
        return isAvailable && SystemLanguageModel.default.capabilities.contains(.vision)
    }

    /// A photo, or a screenshot with little text, is shown to the model itself: what it shows is the name.
    public func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool {
        Prompt.wantsImage(analysis) && Self.canSeeImages && OllamaGenerator.isImage(imageURL)
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        let showImage = attachesImage(for: analysis, imageURL: imageURL)
        guard showImage || Prompt.hasSomethingToRead(analysis) else { throw NameGeneratorError.nothingToRead }
        let session = LanguageModelSession(instructions: Prompt.instructions(for: language, photo: analysis.isPhoto))
        var text = Prompt.input(for: analysis)
        if showImage && !analysis.isPhoto { text += "\n" + Prompt.sparseScreenshotNote }
        let input = Self.prompt(text, image: showImage ? imageURL : nil)
        // Greedy decoding: the same screen gets the same name.
        let options = GenerationOptions(samplingMode: .greedy)
        switch (language == .bilingual, analysis.isPhoto) {
        case (true, false):
            let g = try await session.respond(to: input, generating: GeneratedBilingualName.self, options: options).content
            return NameSuggestion(
                slug: g.slug, slugLocalized: g.slugLocalized,
                keywords: Prompt.mergeKeywords(english: g.keywordsEnglish, japanese: g.keywordsJapanese))
        case (true, true):
            let g = try await session.respond(to: input, generating: GeneratedBilingualPhotoName.self, options: options).content
            return NameSuggestion(
                slug: g.slug, slugLocalized: g.slugLocalized,
                keywords: Prompt.mergeKeywords(english: g.keywordsEnglish, japanese: g.keywordsJapanese))
        case (false, false):
            let g = try await session.respond(to: input, generating: GeneratedName.self, options: options).content
            return NameSuggestion(slug: g.slug, slugLocalized: g.slugLocalized, keywords: g.keywords)
        case (false, true):
            let g = try await session.respond(to: input, generating: GeneratedPhotoName.self, options: options).content
            return NameSuggestion(slug: g.slug, slugLocalized: g.slugLocalized, keywords: g.keywords)
        }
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
