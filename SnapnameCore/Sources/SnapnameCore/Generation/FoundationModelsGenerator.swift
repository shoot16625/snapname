import Foundation
import FoundationModels

@Generable
struct GeneratedName {
    @Guide(description: "2-6 lowercase English words joined by hyphens")
    var slug: String
    @Guide(description: "A short name in the main language of the screen")
    var slugLocalized: String
    @Guide(description: "Search keywords in Japanese and English", .count(3...8))
    var keywords: [String]
}

public struct FoundationModelsGenerator: NameGenerator {
    public let name = "apple"

    public init() {}

    public static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Loads the on-device model ahead of the first request. Does nothing when the model is unavailable.
    public static func prewarm() {
        guard isAvailable else { return }
        LanguageModelSession(instructions: Prompt.instructions).prewarm()
    }

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        let session = LanguageModelSession(instructions: Prompt.instructions)
        let result = try await session.respond(to: Prompt.input(for: analysis), generating: GeneratedName.self)
        let g = result.content
        return NameSuggestion(slug: g.slug, slugLocalized: g.slugLocalized, keywords: g.keywords)
    }
}
