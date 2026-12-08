import Foundation

public struct RenameRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var originalURL: URL
    public var renamedURL: URL
    public var addedTags: [String]
    public var date: Date
    /// Non-fatal problems met while processing. Not persisted.
    public var warnings: [SnapnameWarning] = []

    private enum CodingKeys: String, CodingKey {
        case id, originalURL, renamedURL, addedTags, date
    }

    public init(id: UUID, originalURL: URL, renamedURL: URL, addedTags: [String], date: Date, warnings: [SnapnameWarning] = []) {
        self.id = id
        self.originalURL = originalURL
        self.renamedURL = renamedURL
        self.addedTags = addedTags
        self.date = date
        self.warnings = warnings
    }
}

public enum SnapnameWarning: String, Codable, Sendable { case tagsFailed, keywordsFailed, markFailed }

public enum UndoError: Error, Equatable {
    case renamedFileMissing
    case originalNameTaken
}
