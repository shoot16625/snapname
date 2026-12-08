import CoreServices
import Foundation
import Synchronization

/// Something that reports the URLs of files that newly appear in a folder.
public protocol FileEventSource: Sendable {
    func events() -> AsyncStream<URL>
}

/// Watches one folder with FSEvents and reports files that are created in it, or renamed into it.
///
/// - Only direct children of the folder are reported, never files in subfolders.
/// - Only paths that exist at the time the event arrives are reported (a rename produces
///   events for both the old and the new path; the old one is gone).
/// - Only events after the stream starts are reported; existing files are not replayed.
///
/// Ownership: the FSEvents callback holds the watcher unretained, so the stream does NOT keep
/// the watcher alive. The caller must keep a strong reference to the watcher for as long as it
/// iterates the stream. When the watcher is released (or the stream is cancelled), FSEvents is
/// stopped and the stream finishes.
///
/// `events()` may be called once. A second call returns a stream that finishes immediately.
public final class FolderWatcher: FileEventSource, @unchecked Sendable {
    private struct StreamBox: @unchecked Sendable { let ref: FSEventStreamRef }

    private struct State {
        var continuation: AsyncStream<URL>.Continuation?
        var stream: StreamBox?
        var started = false
    }

    private let folder: URL
    private let latency: TimeInterval
    private let queue = DispatchQueue(label: "snapname.folder-watcher")
    private let queueKey = DispatchSpecificKey<Void>()
    private let state = Mutex(State())

    public init(folder: URL, latency: TimeInterval = 0.2) {
        self.folder = folder.standardizedFileURL.resolvingSymlinksInPath()
        self.latency = latency
        queue.setSpecific(key: queueKey, value: ())
    }

    deinit { stop() }

    public func events() -> AsyncStream<URL> {
        let alreadyStarted = state.withLock { s -> Bool in
            defer { s.started = true }
            return s.started
        }
        if alreadyStarted { return AsyncStream { $0.finish() } }

        let (stream, continuation) = AsyncStream<URL>.makeStream(bufferingPolicy: .unbounded)
        continuation.onTermination = { [weak self] _ in self?.stop() }

        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
        let callback: FSEventStreamCallback = { _, info, count, paths, eventFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let cfPaths = unsafeBitCast(paths, to: CFArray.self) as? [String] ?? []
            watcher.handle(paths: cfPaths, flags: UnsafeBufferPointer(start: eventFlags, count: count))
        }
        guard let fsStream = FSEventStreamCreate(
            nil, callback, &context, [folder.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        else {
            continuation.finish()
            return stream
        }
        state.withLock { s in
            s.continuation = continuation
            s.stream = StreamBox(ref: fsStream)
        }
        FSEventStreamSetDispatchQueue(fsStream, queue)
        FSEventStreamStart(fsStream)
        return stream
    }

    private func handle(paths: [String], flags: UnsafeBufferPointer<FSEventStreamEventFlags>) {
        let wanted = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed)
        let isFile = FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsFile)
        for (path, flag) in zip(paths, flags) {
            guard flag & isFile != 0, flag & wanted != 0 else { continue }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let parent = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            guard parent == folder else { continue }
            _ = state.withLock { $0.continuation }?.yield(url)
        }
    }

    /// Idempotent: whichever of stream termination and deinit comes first does the work.
    private func stop() {
        let (fsStream, continuation) = state.withLock { s in
            defer { s.stream = nil; s.continuation = nil }
            return (s.stream, s.continuation)
        }
        if let fsStream = fsStream?.ref {
            FSEventStreamStop(fsStream)
            FSEventStreamInvalidate(fsStream)
            FSEventStreamRelease(fsStream)
            // Let a callback that is already running finish before the watcher goes away.
            if DispatchQueue.getSpecific(key: queueKey) == nil { queue.sync {} }
        }
        continuation?.finish()
    }
}
