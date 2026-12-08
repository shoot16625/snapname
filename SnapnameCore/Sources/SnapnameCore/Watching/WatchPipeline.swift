import Foundation

public enum PipelineEvent: Sendable {
    case renamed(RenameRecord)
    case skipped(URL, SkipReason)
    /// The string is a short, human-readable description of the error.
    case failed(URL, String)
}

/// File events in, renamed files out, for one watched folder.
///
/// Flow per URL: filter, wait for the write to finish, filter again, skip files that were already in
/// the folder when watching started (or resumed), then `Snapnamer.process`, `HistoryStore.append`.
/// Processing is strictly serial: one file at a time.
public actor WatchPipeline {
    private let folder: URL
    private let source: any FileEventSource
    private let snapnamer: Snapnamer
    private let filter: CaptureFilter
    private let history: HistoryStore
    private let appName: @Sendable (Date) async -> String?
    private let waitForWrite: @Sendable (URL) async -> Bool

    private var started = false
    private var paused = false
    /// `fileIdentifier`s of the files that were in the folder when watching started or resumed.
    private var known: Set<UInt64> = []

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
        waitForWrite: @escaping @Sendable (URL) async -> Bool = { await WriteCompletion.waitUntilStable($0) }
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
        known = snapshot()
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
            known = snapshot()
        }
    }

    /// Files directly in the folder that would be processed (the menu's "name unprocessed screenshots").
    public func unprocessedCaptures() -> [URL] {
        directChildren().filter { filter.decision(for: $0) == .process }
    }

    /// Processes files the user confirmed, with the same flow but without the remembered-files check.
    public func processExisting(_ urls: [URL]) -> AsyncStream<PipelineEvent> {
        let (stream, continuation) = AsyncStream<PipelineEvent>.makeStream(bufferingPolicy: .unbounded)
        let task = Task { [weak self] in
            guard let self else { continuation.finish(); return }
            await self.acquire()
            for url in urls {
                if Task.isCancelled { break }
                continuation.yield(await self.handle(url, skipKnown: false))
            }
            await self.release()
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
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
        if case .skip(let reason) = filter.decision(for: url) { return .skipped(url, reason) }
        guard await waitForWrite(url) else { return .skipped(url, .missing) }
        if case .skip(let reason) = filter.decision(for: url) { return .skipped(url, reason) }
        if skipKnown, let id = FileTagger.fileIdentifier(of: url), known.contains(id) {
            return .skipped(url, .alreadyProcessed)
        }
        let capturedAt = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        let app = await appName(capturedAt)
        do {
            let record = try await snapnamer.process(fileAt: url, appName: app, capturedAt: capturedAt)
            // The rename already happened; a history write failure must not hide it.
            try? await history.append(record)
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

    private func directChildren() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsSubdirectoryDescendants])) ?? []
    }

    private func snapshot() -> Set<UInt64> {
        Set(directChildren().compactMap { FileTagger.fileIdentifier(of: $0) })
    }
}
