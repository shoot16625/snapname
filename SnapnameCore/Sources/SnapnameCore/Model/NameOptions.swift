public enum NameLanguage: String, Codable, Sendable, CaseIterable {
    case english, localized, bilingual
}

public struct NameOptions: Codable, Sendable, Equatable {
    public var language: NameLanguage
    public var includeTimestamp: Bool
    public var timestampFormat: String
    public var maxLength: Int

    public init(
        language: NameLanguage = .bilingual,
        includeTimestamp: Bool = true,
        timestampFormat: String = "yyyy-MM-dd_HHmm",
        maxLength: Int = 60
    ) {
        self.language = language
        self.includeTimestamp = includeTimestamp
        self.timestampFormat = timestampFormat
        self.maxLength = maxLength
    }
}
