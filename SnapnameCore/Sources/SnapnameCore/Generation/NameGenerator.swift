import Foundation

public protocol NameGenerator: Sendable {
    var name: String { get }
    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion
    /// Whether `suggest` sends the image itself to the model, not only the text read from it (for the debug trace).
    func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool
    /// Starts loading the model, so a request made soon after does not wait for it. Must return at once.
    func prewarm()
}

extension NameGenerator {
    public func attachesImage(for analysis: ImageAnalysis, imageURL: URL) -> Bool { false }
    public func prewarm() {}
}

public enum NameGeneratorError: Error, Equatable {
    /// No text and no labels: a text-only model could only make a name up.
    case nothingToRead
}
