public struct NameSuggestion: Codable, Sendable, Equatable {
    public var slug: String
    public var slugLocalized: String?
    public var keywords: [String]

    public init(slug: String, slugLocalized: String? = nil, keywords: [String] = []) {
        self.slug = slug
        self.slugLocalized = slugLocalized
        self.keywords = keywords
    }
}
