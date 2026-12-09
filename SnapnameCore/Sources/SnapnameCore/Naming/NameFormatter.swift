import Foundation

public struct NameFormatter: Sendable {
    public static let maxTags = 8
    public static let maxTagLength = 40

    private let options: NameOptions
    private let timeZone: TimeZone

    public init(options: NameOptions, timeZone: TimeZone = .current) {
        self.options = options
        self.timeZone = timeZone
    }

    /// 拡張子なしの名前。`.{拡張子}` の分を差し引いて maxLength に収める。
    /// slug が空、または収める余地がなければ nil。
    /// `place` (where a photo was taken) goes between the timestamp and the slug, when there is room for it.
    public func baseName(for suggestion: NameSuggestion, capturedAt: Date, pathExtension: String, place: String? = nil) -> String? {
        build(for: suggestion, capturedAt: capturedAt, reserved: Self.suffix(pathExtension).count, place: place)
    }

    public func fileName(for suggestion: NameSuggestion, capturedAt: Date, pathExtension: String, place: String? = nil) -> String? {
        baseName(for: suggestion, capturedAt: capturedAt, pathExtension: pathExtension, place: place)
            .map { $0 + Self.suffix(pathExtension) }
    }

    /// The subject keeps at least this many characters; a place that would leave less is dropped.
    static let minSubjectLengthWithPlace = 8

    /// 日時の部分。設定画面の見本もこれを使う。
    public static func timestamp(format: String, at date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date).filter { $0 != "/" && $0 != ":" && $0 != "\0" }
    }

    private static func suffix(_ pathExtension: String) -> String {
        pathExtension.isEmpty ? "" : ".\(pathExtension)"
    }

    public func tags(for suggestion: NameSuggestion) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for keyword in suggestion.keywords {
            var scalars = String.UnicodeScalarView()
            scalars.append(contentsOf: keyword.unicodeScalars.filter { $0.properties.generalCategory != .control })
            let tag = String(String(scalars).trimmingCharacters(in: .whitespaces).prefix(Self.maxTagLength))
            if tag.isEmpty { continue }
            if options.language == .english, !tag.unicodeScalars.allSatisfy(\.isASCII) { continue }
            guard seen.insert(tag.lowercased()).inserted else { continue }
            result.append(tag)
            if result.count == Self.maxTags { break }
        }
        return result
    }

    private func build(for suggestion: NameSuggestion, capturedAt: Date, reserved: Int, place: String?) -> String? {
        let slug = resolvedSlug(for: suggestion)
        guard !slug.isEmpty else { return nil }

        var prefix = ""
        if options.includeTimestamp {
            let stamp = Self.timestamp(format: options.timestampFormat, at: capturedAt, timeZone: timeZone)
            prefix = stamp + "_"
        }

        if let place = place.map(placeSlug), !place.isEmpty {
            let room = options.maxLength - prefix.count - reserved - place.count - 1
            if room >= min(slug.count, Self.minSubjectLengthWithPlace) { prefix += place + "_" }
        }

        let budget = options.maxLength - prefix.count - reserved
        guard budget >= 1 else { return nil }
        let truncated = Self.truncate(slug, to: budget)
        guard !truncated.isEmpty else { return nil }
        return prefix + truncated
    }

    private func placeSlug(_ place: String) -> String {
        options.language == .localized ? Slug.localized(place) : Slug.ascii(place)
    }

    private func resolvedSlug(for suggestion: NameSuggestion) -> String {
        if options.language == .localized, let localized = suggestion.slugLocalized {
            let slug = Slug.localized(localized)
            if !slug.isEmpty { return slug }
        }
        return Slug.ascii(suggestion.slug)
    }

    private static func truncate(_ slug: String, to limit: Int) -> String {
        guard slug.count > limit else { return slug }
        let head = Array(slug).prefix(limit)
        var cut = String(head)
        // 次の文字がハイフンなら head はちょうど語の切れ目。そうでなければ直前のハイフンまで戻る。
        let nextIsHyphen = Array(slug)[limit] == "-"
        if !nextIsHyphen, let idx = head.lastIndex(of: "-") {
            cut = String(head[..<idx])
        }
        while cut.hasSuffix("-") { cut.removeLast() }
        return cut
    }
}
