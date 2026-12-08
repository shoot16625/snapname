import Foundation

public protocol NameGenerator: Sendable {
    var name: String { get }
    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion
}

public enum NameGeneratorError: Error, Equatable {
    /// No text and no labels: a text-only model could only make a name up.
    case nothingToRead
}
