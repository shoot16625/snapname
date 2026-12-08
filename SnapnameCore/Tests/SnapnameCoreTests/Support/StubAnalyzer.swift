import Foundation
import SnapnameCore

struct StubAnalyzer: ImageAnalyzer {
    var analysis = ImageAnalysis(recognizedText: "", labels: [])
    var onAnalyze: @Sendable () -> Void = {}
    var error: (any Error)?

    func analyze(fileAt url: URL) async throws -> ImageAnalysis {
        onAnalyze()
        if let error { throw error }
        return analysis
    }
}
