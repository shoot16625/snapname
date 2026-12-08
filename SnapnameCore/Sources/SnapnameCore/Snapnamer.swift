import Foundation

public struct NamePlan: Sendable, Equatable {
    public var fileName: String
    public var baseName: String
    public var pathExtension: String
    public var tags: [String]
    public var usedGenerator: String
}

public enum SnapnameError: Error, Equatable {
    case fileMissing
    case alreadyProcessed
    case noName
}

public struct Snapnamer: Sendable {
    private let analyzer: any ImageAnalyzer
    private let chain: GeneratorChain
    private let options: NameOptions
    private let timeZone: TimeZone
    private let writeSpotlightKeywords: Bool

    public init(
        analyzer: any ImageAnalyzer = VisionAnalyzer(),
        chain: GeneratorChain,
        options: NameOptions,
        timeZone: TimeZone = .current,
        writeSpotlightKeywords: Bool = true
    ) {
        self.analyzer = analyzer
        self.chain = chain
        self.options = options
        self.timeZone = timeZone
        self.writeSpotlightKeywords = writeSpotlightKeywords
    }

    /// Decides the new name and tags without touching the file.
    public func plan(fileAt url: URL, appName: String?, capturedAt: Date? = nil) async throws -> NamePlan {
        guard FileManager.default.fileExists(atPath: url.path) else { throw SnapnameError.fileMissing }
        let date = capturedAt ?? Self.creationDate(of: url) ?? Date()

        var analysis: ImageAnalysis
        do {
            analysis = try await analyzer.analyze(fileAt: url)
        } catch where !FileManager.default.fileExists(atPath: url.path) {
            throw SnapnameError.fileMissing
        }
        analysis.appName = appName

        let (suggestion, used) = await chain.suggest(for: analysis, imageURL: url)
        let formatter = NameFormatter(options: options, timeZone: timeZone)
        let ext = url.pathExtension

        var suggestionUsed = suggestion
        var generator = used
        var base = formatter.baseName(for: suggestion, capturedAt: date, pathExtension: ext)
        if base == nil {
            let keyword = KeywordGenerator()
            if let s = try? await keyword.suggest(for: analysis, imageURL: url) {
                suggestionUsed = s
                generator = keyword.name
                base = formatter.baseName(for: s, capturedAt: date, pathExtension: ext)
            }
        }
        guard let base else { throw SnapnameError.noName }
        return NamePlan(
            fileName: ext.isEmpty ? base : "\(base).\(ext)",
            baseName: base,
            pathExtension: ext,
            tags: formatter.tags(for: suggestionUsed),
            usedGenerator: generator)
    }

    /// Renames, tags and marks the file as processed.
    public func process(fileAt url: URL, appName: String?, capturedAt: Date? = nil, force: Bool = false) async throws -> RenameRecord {
        if !force, FileTagger.isProcessed(url) { throw SnapnameError.alreadyProcessed }
        let plan = try await plan(fileAt: url, appName: appName, capturedAt: capturedAt)

        // The file may have vanished or been processed while we were reading it.
        guard FileManager.default.fileExists(atPath: url.path) else { throw SnapnameError.fileMissing }
        if !force, FileTagger.isProcessed(url) { throw SnapnameError.alreadyProcessed }

        // Mark first: the xattr travels with the rename, so the renamed file is never visible unmarked.
        var warnings: [SnapnameWarning] = []
        do { try FileTagger.markProcessed(url) } catch { warnings.append(.markFailed) }
        let renamed: URL
        do {
            renamed = try SafeRenamer.rename(url, toBaseName: plan.baseName, pathExtension: plan.pathExtension)
        } catch {
            try? FileTagger.clearProcessed(url)
            if case RenameError.fileMissing = error { throw SnapnameError.fileMissing }
            throw error
        }

        // The name is primary; tag failures never undo the rename.
        var added: [String] = []
        do { added = try FileTagger.addTags(plan.tags, to: renamed) } catch { warnings.append(.tagsFailed) }
        var addedKeywords: [String]?
        if writeSpotlightKeywords, !plan.tags.isEmpty {
            do { addedKeywords = try FileTagger.writeSpotlightKeywords(plan.tags, to: renamed) } catch { warnings.append(.keywordsFailed) }
        }

        return RenameRecord(
            id: UUID(), originalURL: url, renamedURL: renamed, addedTags: added, date: Date(),
            fileID: FileTagger.fileIdentifier(of: renamed), addedKeywords: addedKeywords, warnings: warnings)
    }

    private static func creationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
    }
}
