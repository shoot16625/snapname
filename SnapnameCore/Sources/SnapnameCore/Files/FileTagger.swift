import Foundation

public enum FileTagger {
    static let keywordsAttribute = "com.apple.metadata:kMDItemKeywords"
    static let processedAttribute = "party.yoriai.snapname.processed"

    /// Adds Finder tags, keeping existing ones. Returns the tags actually added.
    public static func addTags(_ tags: [String], to url: URL) throws -> [String] {
        var target = url
        let existing = try target.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        var seen = Set(existing.map { $0.lowercased() })
        var added: [String] = []
        for tag in tags where seen.insert(tag.lowercased()).inserted { added.append(tag) }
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

    /// Adds Spotlight keywords, keeping existing ones. Returns only the keywords newly added.
    @discardableResult
    public static func writeSpotlightKeywords(_ keywords: [String], to url: URL) throws -> [String] {
        var merged = existingKeywords(at: url)
        var seen = Set(merged.map { $0.lowercased() })
        var added: [String] = []
        for keyword in keywords where seen.insert(keyword.lowercased()).inserted {
            merged.append(keyword)
            added.append(keyword)
        }
        guard !added.isEmpty else { return [] }
        let data = try PropertyListSerialization.data(fromPropertyList: merged, format: .binary, options: 0)
        try ExtendedAttributes.set(keywordsAttribute, data, at: url)
        return added
    }

    /// Removes keywords (case-insensitive). Removes the attribute when none are left.
    public static func removeSpotlightKeywords(_ keywords: [String], from url: URL) throws {
        let existing = existingKeywords(at: url)
        let drop = Set(keywords.map { $0.lowercased() })
        let remaining = existing.filter { !drop.contains($0.lowercased()) }
        guard remaining.count != existing.count else { return }
        if remaining.isEmpty {
            try ExtendedAttributes.remove(keywordsAttribute, at: url)
        } else {
            let data = try PropertyListSerialization.data(fromPropertyList: remaining, format: .binary, options: 0)
            try ExtendedAttributes.set(keywordsAttribute, data, at: url)
        }
    }

    private static func existingKeywords(at url: URL) -> [String] {
        guard let old = ExtendedAttributes.get(keywordsAttribute, at: url),
              let list = try? PropertyListSerialization.propertyList(from: old, format: nil) as? [String] else { return [] }
        return list
    }

    /// The file's identity (survives renames), or nil if unreadable.
    public static func fileIdentifier(of url: URL) -> UInt64? {
        // URL caches resource values per instance; a stale identifier would defeat the identity check.
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return (try? fresh.resourceValues(forKeys: [.fileIdentifierKey]).fileIdentifier) ?? nil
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
