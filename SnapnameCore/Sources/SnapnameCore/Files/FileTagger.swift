import Foundation

public enum FileTagger {
    static let keywordsAttribute = "com.apple.metadata:kMDItemKeywords"
    static let processedAttribute = "party.yoriai.snapname.processed"

    /// Adds Finder tags, keeping existing ones. Returns the tags actually added.
    public static func addTags(_ tags: [String], to url: URL) throws -> [String] {
        var target = url
        let existing = try target.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        var seen = Set(existing)
        var added: [String] = []
        for tag in tags where seen.insert(tag).inserted { added.append(tag) }
        guard !added.isEmpty else { return [] }
        var values = URLResourceValues()
        values.tagNames = existing + added
        try target.setResourceValues(values)
        return added
    }

    public static func removeTags(_ tags: [String], from url: URL) throws {
        var target = url
        let existing = try target.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        let remaining = existing.filter { !tags.contains($0) }
        guard remaining.count != existing.count else { return }
        var values = URLResourceValues()
        values.tagNames = remaining
        try target.setResourceValues(values)
    }

    public static func writeSpotlightKeywords(_ keywords: [String], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: keywords, format: .binary, options: 0)
        try ExtendedAttributes.set(keywordsAttribute, data, at: url)
    }

    public static func isProcessed(_ url: URL) -> Bool {
        ExtendedAttributes.get(processedAttribute, at: url) != nil
    }

    public static func markProcessed(_ url: URL) throws {
        try ExtendedAttributes.set(processedAttribute, Data("1".utf8), at: url)
    }

    public static func clearProcessed(_ url: URL) throws {
        try ExtendedAttributes.remove(processedAttribute, at: url)
    }
}
