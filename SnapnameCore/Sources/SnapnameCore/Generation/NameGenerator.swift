import Foundation

public protocol NameGenerator: Sendable {
    var name: String { get }
    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion
    /// Whether `suggest` sends the image itself to the model, not only the text read from it (for the debug trace).
    func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool
}

extension NameGenerator {
    public func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool { false }
}

public enum NameGeneratorError: Error, Equatable {
    /// No text and no labels: a text-only model could only make a name up.
    case nothingToRead
}
