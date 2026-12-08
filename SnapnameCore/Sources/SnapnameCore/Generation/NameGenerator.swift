import Foundation

public protocol NameGenerator: Sendable {
    var name: String { get }
    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion
}
