import Foundation

public struct RenameRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var originalURL: URL
    public var renamedURL: URL
    public var addedTags: [String]
    public var date: Date

    public init(id: UUID, originalURL: URL, renamedURL: URL, addedTags: [String], date: Date) {
        self.id = id
        self.originalURL = originalURL
        self.renamedURL = renamedURL
        self.addedTags = addedTags
        self.date = date
    }
}

public enum UndoError: Error, Equatable {
    case renamedFileMissing
    case originalNameTaken
}
