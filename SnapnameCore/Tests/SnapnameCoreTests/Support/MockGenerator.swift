import Foundation
import SnapnameCore

struct MockGenerator: NameGenerator {
    var name: String
    var result: Result<NameSuggestion, Error>
    var delay: Duration = .zero

    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        if delay > .zero { try await Task.sleep(for: delay) }
        return try result.get()
    }
}
