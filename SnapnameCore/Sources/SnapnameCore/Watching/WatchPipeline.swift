import Foundation
import os

public enum PipelineEvent: Sendable {
    case renamed(RenameRecord)
    case skipped(URL, SkipReason)
    /// The string is a short, human-readable description of the error.
    case failed(URL, String)
}

/// File events in, renamed files out, for one watched folder.
///
/// Flow per URL: filter, wait for the write to finish, filter again, skip files that were already in
/// the folder when watching started (or resumed) or that were created before that, then `Snapnamer.process`, `HistoryStore.append`.
/// Processing is strictly serial: one file at a time.
public actor WatchPipeline {
    private let folder: URL
    private let source: any FileEventSource
    private var snapnamer: Snapnamer
    private var filter: CaptureFilter
    private let history: HistoryStore
    private let appName: @Sendable (Date) async -> String?
    private let waitForWrite: @Sendable (URL) async -> Bool

    private var started = false
    private var paused = false
    /// `fileIdentifier`s of the files that were in the folder when watching started or resumed,
    /// plus the files this pipeline renamed (so a file whose processed mark could not be written is not renamed again).
    private var known: Set<UInt64> = []
    /// When watching last started or resumed. A file saved as a new inode (e.g. Preview's safe-save)
    /// keeps its creation date, so files created before this are left alone too.
    private var watchingSince = Date()
    /// Files created up to this long before `watchingSince` are already covered by the snapshot.
    private static let creationSlack: TimeInterval = 2
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "snapname", category: "pipeline")

    private var pending: [URL] = []
    private var draining = false
    private var sourceFinished = false
    private var continuation: AsyncStream<PipelineEvent>.Continuation?
    private var reader: Task<Void, Never>?

    // Serializes `processExisting` against the event loop.
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(
        folder: URL,
        source: any FileEventSource,
        snapnamer: Snapnamer,
        filter: CaptureFilter,
        history: HistoryStore,
        appName: @escaping @Sendable (Date) async -> String?,
        waitForWrite: @escaping @Sendable (URL) async -> Bool = {
            await WriteCompletion.waitUntilStable($0, timeout: WriteCompletion.timeout(for: $0))
        }
    ) {
        self.folder = folder
        self.source = source
        self.snapnamer = snapnamer
        self.filter = filter
        self.history = history
        self.appName = appName
        self.waitForWrite = waitForWrite
    }

    /// Starts watching. May be called once; a second call returns a stream that finishes immediately.
    /// The returned stream finishes when the source's stream finishes (after queued files are done),
    /// or when the consumer stops iterating.
    public func start() -> AsyncStream<PipelineEvent> {
        guard !started else { return AsyncStream { $0.finish() } }
        started = true
        rememberExistingFiles()
        let (stream, continuation) = AsyncStream<PipelineEvent>.makeStream(bufferingPolicy: .unbounded)
        self.continuation = continuation
        let events = source.events()
        reader = Task { [weak self] in
            for await url in events {
                guard let self else { return }
                await self.receive(url)
            }
            await self?.sourceDidFinish()
        }
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stop() }
        }
        return stream
    }

    /// While paused, URLs that arrive are dropped (never processed later). On resume, the files
    /// present at that moment are remembered again, so nothing from the pause is processed.
    public func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        if value {
            pending.removeAll()
        } else {
            rememberExistingFiles()
        }
    }

    /// Files directly in the folder that would be processed (the menu's "name unprocessed screenshots").
    /// Only files that still have macOS's default name: a name the user gave by hand is never replaced.
    public func unprocessedCaptures() async -> [URL] {
        var result: [URL] = []
        for url in directChildren() where Self.hasDefaultName(url) {
            if await filter.decision(for: url) == .process { result.append(url) }
        }
        return result
    }

    /// Processes files the user confirmed, with the same flow but without the remembered-files check.
    /// Files whose name no longer has macOS's default date and time are skipped (`.renamedByUser`).
    public func processExisting(_ urls: [URL]) -> AsyncStream<PipelineEvent> {
        let (stream, continuation) = AsyncStream<PipelineEvent>.makeStream(bufferingPolicy: .unbounded)
        let task = Task { [weak self] in
            guard let self else { continuation.finish(); return }
            await self.acquire()
            for url in urls {
                if Task.isCancelled { break }
                guard Self.hasDefaultName(url) else {
                    continuation.yield(.skipped(url, .renamedByUser))
                    continue
                }
                continuation.yield(await self.handle(url, skipKnown: false))
            }
            await self.release()
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Replaces the naming and filtering settings. Applies to files whose handling starts after this call;
    /// queued files and the remembered files are kept.
    public func update(snapnamer: Snapnamer, filter: CaptureFilter) {
        self.snapnamer = snapnamer
        self.filter = filter
    }

    // MARK: - Event loop

    private func receive(_ url: URL) {
        guard !paused else { return }
        pending.append(url)
        if !draining {
            draining = true
            Task { await self.drain() }
        }
    }

    private func drain() async {
        await acquire()
        while !pending.isEmpty {
            let url = pending.removeFirst()
            continuation?.yield(await handle(url, skipKnown: true))
        }
        release()
        draining = false
        // A URL may have arrived while we were releasing.
        if !pending.isEmpty { draining = true; await drain() } else if sourceFinished { continuation?.finish() }
    }

    private func sourceDidFinish() {
        sourceFinished = true
        if !draining { continuation?.finish() }
    }

    private func stop() {
        reader?.cancel()
        pending.removeAll()
        continuation = nil
    }

    private func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }

    // MARK: - One file

    private func handle(_ url: URL, skipKnown: Bool) async -> PipelineEvent {
        // Settings as they were when this file's handling began, even if `update` runs meanwhile.
        let filter = self.filter
        let snapnamer = self.snapnamer
        // A recording is written in place and gets its QuickTime author at the end, so an unrecognised
        // movie is judged again after the write completes. So is an image while photos are on: a photo copied
        // in place has no readable metadata until the copy is done. Everything else is skipped right away.
        if case .skip(let reason) = await filter.decision(for: url),
           !(reason == .notScreenCapture
             && (ScreenCaptureDetector.isMovie(url) || (filter.includePhotos && OllamaGenerator.isImage(url)))) {
            return .skipped(url, reason)
        }
        // Waiting for the write takes a moment: load the model meanwhile.
        snapnamer.prewarm()
        guard await waitForWrite(url) else { return .skipped(url, .missing) }
        if case .skip(let reason) = await filter.decision(for: url) { return .skipped(url, reason) }
        if skipKnown, let id = FileTagger.fileIdentifier(of: url), known.contains(id) {
            return .skipped(url, .alreadyProcessed)
        }
        let dates = try? url.resourceValues(forKeys: [.creationDateKey, .addedToDirectoryDateKey])
        let created = dates?.creationDate
        // AirDrop keeps a photo's creation date (when it was taken), so a photo counts from when it was added
        // to the folder. A safe-save (`replaceItemAt`) keeps the added date too, so an edited old photo stays skipped.
        var arrived = created
        if filter.includePhotos, let added = dates?.addedToDirectoryDate, PhotoMetadata.read(url) != nil {
            arrived = max(created ?? added, added)
        }
        if skipKnown, let arrived, arrived < watchingSince.addingTimeInterval(-Self.creationSlack) {
            return .skipped(url, .existedBeforeWatching)
        }
        let capturedAt = created ?? Date()
        let app = await appName(capturedAt)
        do {
            let record = try await snapnamer.process(fileAt: url, appName: app, capturedAt: capturedAt)
            if let id = record.fileID ?? FileTagger.fileIdentifier(of: record.renamedURL) { known.insert(id) }
            // The rename already happened; a history write failure must not hide it.
            do { try await history.append(record) } catch {
                Self.log.error("could not save history: \(String(describing: error), privacy: .public)")
            }
            return .renamed(record)
        } catch SnapnameError.fileMissing {
            return .skipped(url, .missing)
        } catch SnapnameError.alreadyProcessed {
            return .skipped(url, .alreadyProcessed)
        } catch {
            return .failed(url, Self.describe(error))
        }
    }

    private static func describe(_ error: Error) -> String {
        if error is LocalizedError { return error.localizedDescription }
        return String(describing: error)
    }

    // MARK: - Folder

    private static func hasDefaultName(_ url: URL) -> Bool {
        ScreenshotName.hasDefaultTimestamp(url.deletingPathExtension().lastPathComponent)
    }

    private func directChildren() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsSubdirectoryDescendants])) ?? []
    }

    private func rememberExistingFiles() {
        watchingSince = Date()
        known = Set(directChildren().compactMap { FileTagger.fileIdentifier(of: $0) })
    }
}
