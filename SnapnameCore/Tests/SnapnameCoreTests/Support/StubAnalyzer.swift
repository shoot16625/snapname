import Foundation
import SnapnameCore

struct StubAnalyzer: ImageAnalyzer {
    var analysis = ImageAnalysis(recognizedText: "", labels: [])
    var onAnalyze: @Sendable () -> Void = {}

    func analyze(fileAt url: URL) async throws -> ImageAnalysis {
        onAnalyze()
        return analysis
    }
}
