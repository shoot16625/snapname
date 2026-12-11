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
    private let placeLookup: (any PlaceLookup)?

    /// `placeLookup`: how a photo's place is found; `nil` (the default) leaves the place out of the name
    /// and keeps the coordinates on this Mac.
    public init(
        analyzer: any ImageAnalyzer = VisionAnalyzer(),
        chain: GeneratorChain,
        options: NameOptions,
        timeZone: TimeZone = .current,
        writeSpotlightKeywords: Bool = true,
        placeLookup: (any PlaceLookup)? = nil
    ) {
        self.analyzer = analyzer
        self.chain = chain
        self.options = options
        self.timeZone = timeZone
        self.writeSpotlightKeywords = writeSpotlightKeywords
        self.placeLookup = placeLookup
    }

    /// Starts loading the name generator's model, for a file that is about to be named.
    public func prewarm() {
        chain.prewarm()
    }

    /// Decides the new name and tags without touching the file.
    public func plan(fileAt url: URL, appName: String?, capturedAt: Date? = nil) async throws -> NamePlan {
        guard FileManager.default.fileExists(atPath: url.path) else { throw SnapnameError.fileMissing }
        let photo = PhotoMetadata.read(url, timeZone: timeZone)
        // A photo is named for when it was taken, not when it reached this Mac.
        let date = photo?.takenAt ?? capturedAt ?? Self.creationDate(of: url) ?? Date()
        // The model loads while the text is read.
        chain.prewarm()

        var analysis: ImageAnalysis
        do {
            analysis = try await analyzer.analyze(fileAt: url)
        } catch where !FileManager.default.fileExists(atPath: url.path) {
            throw SnapnameError.fileMissing
        }
        var place: String?
        var placeTags: [String] = []
        if let photo {
            // The frontmost app says nothing about a photo taken elsewhere.
            analysis.appName = nil
            analysis.isPhoto = true
            if let placeLookup, let lat = photo.latitude, let lon = photo.longitude {
                let found = await placeLookup.place(latitude: lat, longitude: lon, language: options.language)
                place = found?.name
                placeTags = found?.tags ?? []
                analysis.place = place
            }
        } else {
            analysis.appName = appName
        }

        var (suggestion, used) = await chain.suggest(for: analysis, imageURL: url)
        // Models put the place in the subject too, though told not to.
        if let place { suggestion.slug = NameCheck.dropPlace(suggestion.slug, place: place) }
        let formatter = NameFormatter(options: options, timeZone: timeZone)
        let ext = url.pathExtension

        var suggestionUsed = suggestion
        var generator = used
        var base = formatter.baseName(for: suggestion, capturedAt: date, pathExtension: ext, place: place)
        if base == nil {
            let keyword = KeywordGenerator()
            if let s = try? await keyword.suggest(for: analysis, imageURL: url) {
                suggestionUsed = s
                generator = keyword.name
                base = formatter.baseName(for: s, capturedAt: date, pathExtension: ext, place: place)
            }
        }
        guard let base else { throw SnapnameError.noName }
        suggestionUsed.keywords.insert(contentsOf: placeTags, at: 0)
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
