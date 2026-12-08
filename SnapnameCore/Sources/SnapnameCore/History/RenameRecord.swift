import Foundation

public struct RenameRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var originalURL: URL
    public var renamedURL: URL
    public var addedTags: [String]
    public var date: Date
    /// `fileIdentifier` of the renamed file; undo and rename refuse if the file at `renamedURL` differs.
    public var fileID: UInt64?
    /// Spotlight keywords this rename added (so undo removes only those).
    public var addedKeywords: [String]?
    /// Non-fatal problems met while processing. Not persisted.
    public var warnings: [SnapnameWarning] = []

    private enum CodingKeys: String, CodingKey {
        case id, originalURL, renamedURL, addedTags, date, fileID, addedKeywords
    }

    public init(id: UUID, originalURL: URL, renamedURL: URL, addedTags: [String], date: Date, fileID: UInt64? = nil, addedKeywords: [String]? = nil, warnings: [SnapnameWarning] = []) {
        self.id = id
        self.originalURL = originalURL
        self.renamedURL = renamedURL
        self.addedTags = addedTags
        self.date = date
        self.fileID = fileID
        self.addedKeywords = addedKeywords
        self.warnings = warnings
    }
}

public enum SnapnameWarning: String, Codable, Sendable { case tagsFailed, keywordsFailed, markFailed }

public enum UndoError: Error, Equatable {
    case renamedFileMissing
    case originalNameTaken
    case fileChanged
}
