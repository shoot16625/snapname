import CoreGraphics
import Foundation
import Vision

public protocol ImageAnalyzer: Sendable {
    /// `appName` は常に `nil`。呼び出し側が埋める。
    func analyze(fileAt url: URL) async throws -> ImageAnalysis
}

public struct VisionAnalyzer: ImageAnalyzer {
    let maxTextLength: Int
    let maxLabels: Int
    let minLabelConfidence: Float

    public init(maxTextLength: Int = 2000, maxLabels: Int = 5, minLabelConfidence: Float = 0.3) {
        self.maxTextLength = maxTextLength
        self.maxLabels = maxLabels
        self.minLabelConfidence = minLabelConfidence
    }

    public func analyze(fileAt url: URL) async throws -> ImageAnalysis {
        var lines: [String] = []
        var seenLines = Set<String>()
        var scores: [String: Float] = [:]
        var firstSeen: [String: Int] = [:]

        func read(_ result: (lines: [String], labels: [(String, Float)])) {
            for line in result.lines where seenLines.insert(line).inserted {
                lines.append(line)
            }
            for (label, confidence) in result.labels {
                scores[label, default: 0] += confidence
                if firstSeen[label] == nil { firstSeen[label] = firstSeen.count }
            }
        }

        if ["mov", "mp4"].contains(url.pathExtension.lowercased()) {
            for frame in try await VideoFrames.extract(from: url) {
                read(try await recognize(.image(frame)))
            }
        } else {
            read(try await recognize(.url(url)))
        }

        let labels = scores
            .filter { $0.value >= minLabelConfidence }
            .sorted { ($0.value, -firstSeen[$0.key]!) > ($1.value, -firstSeen[$1.key]!) }
            .prefix(maxLabels)
            .map(\.key)
        let text = String(lines.joined(separator: "\n").prefix(maxTextLength))
        return ImageAnalysis(recognizedText: text, labels: labels, appName: nil)
    }

    private enum Input {
        case url(URL)
        case image(CGImage)
    }

    private func recognize(_ input: Input) async throws -> (lines: [String], labels: [(String, Float)]) {
        // 日本語を先にすると英語の読み間違いが増え、英語を先にすると日本語が落ちる。
        // 両方で読み、日本語を含む行は日本語優先の結果から、それ以外の行は英語優先の結果から取る。
        let japaneseFirst = try await recognizeText(input, languages: ["ja-JP", "en-US"])
        let englishFirst = try await recognizeText(input, languages: ["en-US", "ja-JP"])
        let lines = japaneseFirst.map { observation -> (y: CGFloat, text: String) in
            guard !Self.containsJapanese(observation.text),
                  let match = englishFirst.min(by: { abs($0.y - observation.y) < abs($1.y - observation.y) }),
                  abs(match.y - observation.y) < 0.02,
                  !Self.containsJapanese(match.text) else { return observation }
            return match
        }
        .sorted { $0.y > $1.y }
        .map(\.text)

        let classifications: [ClassificationObservation]
        switch input {
        case .url(let url): classifications = try await ClassifyImageRequest().perform(on: url)
        case .image(let image): classifications = try await ClassifyImageRequest().perform(on: image)
        }
        let labels = classifications
            .filter { $0.confidence >= minLabelConfidence }
            .map { ($0.identifier, $0.confidence) }
        return (lines, labels)
    }

    /// (上端の y, 文字)。boundingBox は左下原点なので、大きいほど上。
    private func recognizeText(_ input: Input, languages: [String]) async throws -> [(y: CGFloat, text: String)] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations: [RecognizedTextObservation]
        switch input {
        case .url(let url): observations = try await request.perform(on: url)
        case .image(let image): observations = try await request.perform(on: image)
        }
        return observations.compactMap { o in
            o.topCandidates(1).first.map { (o.boundingBox.cgRect.maxY, $0.string) }
        }
    }

    private static func containsJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }
}
