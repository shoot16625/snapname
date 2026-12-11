import Foundation
import NaturalLanguage

/// LLM を使わない名前。決して throw しない。
public struct KeywordGenerator: NameGenerator {
    public let name = "keywords"

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "you", "this", "that", "from", "are", "was",
        "have", "not", "but", "all", "can", "http", "https", "www", "com",
    ]

    public init() {}

    public func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        let text = analysis.recognizedText
        // A browser's name says nothing about the page it shows.
        let appName = analysis.appName.flatMap { Prompt.isWebBrowser($0) ? nil : $0 }
        let words = Self.frequentEnglishWords(in: text, limit: 4)

        var candidates: [String] = []
        // The screen's main heading says what it is better than the most frequent words.
        let heading = ScreenHeading.find(in: analysis.textLines)
        if let heading {
            candidates.append(Slug.ascii(heading).split(separator: "-").prefix(5).joined(separator: "-"))
        }
        if !words.isEmpty { candidates.append(words.joined(separator: "-")) }
        if !analysis.labels.isEmpty { candidates.append(analysis.labels.prefix(2).joined(separator: "-")) }
        if let appName { candidates.append(appName) }
        // A photo with nothing to go on is a photo, not a screenshot.
        let lastResort = analysis.isPhoto ? "photo" : "screenshot"
        candidates.append(lastResort)

        // 見出し → 英字の語 → labels → appName → screenshot（写真なら photo）の順
        var slug = lastResort
        for candidate in candidates {
            let s = Slug.ascii(candidate)
            if !s.isEmpty { slug = s; break }
        }

        let nouns = Self.japaneseNouns(in: text, limit: 4)
        var keywords = nouns
        keywords += slug.split(separator: "-").map(String.init)
        keywords += analysis.labels.prefix(2)
        if let appName { keywords.append(appName) }
        var seen = Set<String>()
        keywords = keywords.filter { seen.insert($0).inserted }

        // The heading keeps its Japanese, which the English slug loses ("knit インフラ構成図" → "knit").
        let localized = heading.map { String($0.prefix(80)) } ?? (nouns.isEmpty ? nil : nouns.prefix(3).joined(separator: " "))
        return NameSuggestion(slug: slug, slugLocalized: localized, keywords: keywords)
    }

    private static func frequentEnglishWords(in text: String, limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let word = text[range].lowercased()
            guard word.count >= 3, word.unicodeScalars.allSatisfy({ ("a"..."z").contains(Character($0)) }),
                  !stopWords.contains(word) else { return true }
            if counts[word] == nil { order.append(word) }
            counts[word, default: 0] += 1
            return true
        }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return Array(order.sorted { (counts[$0]!, -rank[$0]!) > (counts[$1]!, -rank[$1]!) }.prefix(limit))
    }

    /// NLTagger の lexicalClass は日本語を OtherWord としか返さない（macOS 27 で確認）ので、
    /// 漢字の連なりとカタカナの連なり（2 文字以上）を名詞として扱う。
    private static func japaneseNouns(in text: String, limit: Int) -> [String] {
        var nouns: [String] = []
        var run = ""
        var runKind = 0
        func flush() {
            if run.count >= 2, !nouns.contains(run), nouns.count < limit { nouns.append(run) }
            run = ""
            runKind = 0
        }
        for character in text {
            let kind = character.unicodeScalars.contains(where: isKanji) ? 1 : character.unicodeScalars.contains(where: isKatakana) ? 2 : 0
            if kind != runKind { flush() }
            if kind != 0 { run.append(character); runKind = kind }
        }
        flush()
        return nouns
    }

    private static func isKanji(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value) || s.value == 0x3005
    }

    private static func isKatakana(_ s: Unicode.Scalar) -> Bool {
        (0x30A1...0x30FA).contains(s.value) || s.value == 0x30FC
    }
}
