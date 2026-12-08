import Foundation

/// Rename history, newest first, persisted as JSON. Holds no images or recognized text.
public actor HistoryStore {
    private let fileURL: URL
    private let limit: Int
    private var items: [RenameRecord]

    public init(fileURL: URL, limit: Int = 20) {
        self.fileURL = fileURL
        self.limit = limit
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // A missing or corrupt file reads as empty; the next save overwrites it.
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? decoder.decode([RenameRecord].self, from: $0) } ?? []
        self.items = Array(loaded.prefix(limit))
    }

    /// Newest first.
    public func records() -> [RenameRecord] { items }

    public func append(_ record: RenameRecord) throws {
        items.insert(record, at: 0)
        if items.count > limit { items.removeLast(items.count - limit) }
        try save()
    }

    /// Call when the user edits the file name after renaming.
    public func replace(_ id: UUID, renamedURL: URL) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].renamedURL = renamedURL
        try save()
    }

    /// Moves the file back to its original name without ever overwriting, then drops the record.
    /// An unknown `id` is reported as `.renamedFileMissing` (nothing to undo).
    public func undo(id: UUID) throws -> URL {
        guard let record = items.first(where: { $0.id == id }) else { throw UndoError.renamedFileMissing }
        try ensureSameFile(record)
        do {
            try SafeRenamer.renameExact(record.renamedURL, to: record.originalURL)
        } catch RenameError.fileMissing {
            // ENOENT is also returned when the original's folder is gone; only drop if the renamed file really is.
            // attributesOfItem does not follow symlinks (lstat).
            if (try? FileManager.default.attributesOfItem(atPath: record.renamedURL.path)) != nil {
                throw RenameError.fileMissing
            }
            drop(id)
            throw UndoError.renamedFileMissing
        } catch RenameError.system(EEXIST) {
            throw UndoError.originalNameTaken
        }
        // The rename is what matters: tag, mark and save failures below must not throw.
        let restored = record.originalURL
        if !record.addedTags.isEmpty { try? FileTagger.removeTags(record.addedTags, from: restored) }
        if let keywords = record.addedKeywords, !keywords.isEmpty { try? FileTagger.removeSpotlightKeywords(keywords, from: restored) }
        // The processed mark stays so the folder watcher does not rename the restored file again.
        drop(id)
        return restored
    }

    /// "Edit name": renames the file to the slugged `toBaseName` (never overwriting) and updates the record.
    public func rename(id: UUID, toBaseName: String) throws -> URL {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw UndoError.renamedFileMissing }
        let record = items[index]
        let base = Slug.localized(Self.droppingExtension(record.renamedURL.pathExtension, from: toBaseName))
        guard !base.isEmpty else { throw RenameError.invalidName }
        try ensureSameFile(record)
        let renamed = try SafeRenamer.rename(record.renamedURL, toBaseName: base, pathExtension: record.renamedURL.pathExtension)
        items[index].renamedURL = renamed
        try save()
        return renamed
    }

    /// "invoice.png" typed for a .png file means "invoice": drop a trailing extension equal to the file's own.
    static func droppingExtension(_ ext: String, from name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ext.isEmpty, trimmed.lowercased().hasSuffix("." + ext.lowercased()) else { return name }
        return String(trimmed.dropLast(ext.count + 1))
    }

    /// Throws `.fileChanged` when the file at `renamedURL` is not the one we renamed.
    /// A missing file is left for the caller's rename to report.
    private func ensureSameFile(_ record: RenameRecord) throws {
        guard let expected = record.fileID, let actual = FileTagger.fileIdentifier(of: record.renamedURL) else { return }
        if actual != expected { throw UndoError.fileChanged }
    }

    private func drop(_ id: UUID) {
        items.removeAll { $0.id == id }
        try? save()
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(items).write(to: fileURL, options: .atomic)
    }
}
