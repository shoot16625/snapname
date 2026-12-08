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
        var textLines: [TextLine]?
        var scores: [String: Float] = [:]
        var firstSeen: [String: Int] = [:]

        func read(_ result: Recognition) {
            // Positions only make sense within one picture: a movie keeps its first frame's.
            if textLines == nil { textLines = result.lines }
            for line in result.lines.map(\.text) where seenLines.insert(line).inserted {
                lines.append(line)
            }
            for (label, confidence) in result.labels {
                scores[label, default: 0] += confidence
                if firstSeen[label] == nil { firstSeen[label] = firstSeen.count }
            }
        }

        let isMovie = ["mov", "mp4"].contains(url.pathExtension.lowercased())
        if isMovie {
            let frames = try await VideoFrames.extract(from: url)
            let results = try await withThrowingTaskGroup(of: (Int, Recognition).self) { group in
                for (i, frame) in frames.enumerated() {
                    group.addTask { (i, try await recognize(.image(frame))) }
                }
                var all: [(Int, Recognition)] = []
                for try await r in group { all.append(r) }
                return all.sorted { $0.0 < $1.0 }.map(\.1)
            }
            results.forEach(read)
        } else {
            read(try await recognize(.url(url)))
        }

        let labels = scores
            .filter { $0.value >= minLabelConfidence }
            .sorted { ($0.value, -firstSeen[$0.key]!) > ($1.value, -firstSeen[$1.key]!) }
            .prefix(maxLabels)
            .map(\.key)
        let text = String(lines.joined(separator: "\n").prefix(maxTextLength))
        return ImageAnalysis(
            recognizedText: text, labels: labels, appName: nil, isScreenRecording: isMovie, textLines: textLines ?? [])
    }

    private enum Input: Sendable {
        case url(URL)
        case image(CGImage)
    }

    private typealias Recognition = (lines: [TextLine], labels: [(String, Float)])

    private func recognize(_ input: Input) async throws -> Recognition {
        // 日本語を先にすると英語の読み間違いが増え、英語を先にすると日本語が落ちる。
        // 両方で読み、日本語を含む行は日本語優先の結果から、それ以外の行は英語優先の結果から取る。
        async let japaneseFirst = recognizeText(input, languages: ["ja-JP", "en-US"])
        async let englishFirst = recognizeText(input, languages: ["en-US", "ja-JP"])
        async let classifications = classify(input)

        let primary = try await japaneseFirst
        let merged: [TextMerge.Line]
        if primary.contains(where: { $0.text.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic } }) {
            merged = TextMerge.merge(japaneseFirst: primary, englishFirst: try await englishFirst)
        } else {
            merged = TextMerge.merge(japaneseFirst: primary, englishFirst: [])
        }
        // Vision's boxes have their origin at the bottom left.
        let lines = merged.map { TextLine(text: $0.text, height: $0.box.height, top: 1 - $0.box.maxY) }
        let labels = try await classifications
            .filter { $0.confidence >= minLabelConfidence }
            .map { ($0.identifier, $0.confidence) }
        return (lines, labels)
    }

    private func classify(_ input: Input) async throws -> [ClassificationObservation] {
        switch input {
        case .url(let url): try await ClassifyImageRequest().perform(on: url)
        case .image(let image): try await ClassifyImageRequest().perform(on: image)
        }
    }

    /// boundingBox は正規化済みで左下原点。
    private func recognizeText(_ input: Input, languages: [String]) async throws -> [TextMerge.Line] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations: [RecognizedTextObservation]
        switch input {
        case .url(let url): observations = try await request.perform(on: url)
        case .image(let image): observations = try await request.perform(on: image)
        }
        return observations.compactMap { o in
            o.topCandidates(1).first.map { TextMerge.Line(text: $0.string, box: o.boundingBox.cgRect) }
        }
    }
}

/// 日本語優先の読み取りと英語優先の読み取りを 1 つにまとめる。
enum TextMerge {
    struct Line: Sendable, Equatable {
        var text: String
        var box: CGRect  // 正規化済み・左下原点
    }

    /// 日本語を含む行は日本語優先の結果のまま。それ以外の行は、枠が最も重なる英語優先の行（日本語を含まないもの）に置き換える。
    /// 上から下、同じ高さなら左から右の順で返す。
    static func merge(japaneseFirst: [Line], englishFirst: [Line]) -> [Line] {
        japaneseFirst.map { line -> Line in
            guard !containsJapanese(line.text) else { return line }
            let best = englishFirst
                .filter { !containsJapanese($0.text) }
                .map { ($0, iou($0.box, line.box)) }
                .max { $0.1 < $1.1 }
            if let best, best.1 >= 0.3 { return best.0 }
            return line
        }
        .sorted { a, b in
            if abs(a.box.maxY - b.box.maxY) > 0.005 { return a.box.maxY > b.box.maxY }
            return a.box.minX < b.box.minX
        }
    }

    private static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull, i.width > 0, i.height > 0 else { return 0 }
        let inter = i.width * i.height
        return inter / (a.width * a.height + b.width * b.height - inter)
    }

    private static func containsJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }
}
