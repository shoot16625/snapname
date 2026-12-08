import XCTest
@testable import SnapnameCore

/// Wraps an AsyncStream iterator so it can be polled from a @Sendable closure.
private final class EventReader: @unchecked Sendable {
    private var iterator: AsyncStream<URL>.Iterator
    init(_ stream: AsyncStream<URL>) { iterator = stream.makeAsyncIterator() }
    func next() async -> URL? { await iterator.next() }
}

final class FolderWatcherTests: XCTestCase {
    private func start(_ dir: TempDirectory) async throws -> (FolderWatcher, EventReader) {
        let watcher = FolderWatcher(folder: dir.url)
        let reader = EventReader(watcher.events())
        try await Task.sleep(for: .milliseconds(300))
        return (watcher, reader)
    }

    func testReportsNewFileInFolder() async throws {
        let dir = TempDirectory()
        let (watcher, reader) = try await start(dir)
        dir.touch("a.png")
        let url = await withTimeout(.seconds(3)) { await reader.next() }
        XCTAssertEqual(url?.lastPathComponent, "a.png")
        withExtendedLifetime(watcher) {}
    }

    func testIgnoresFilesInSubfolders() async throws {
        let dir = TempDirectory()
        let sub = dir.url.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let (watcher, reader) = try await start(dir)
        try Data("x".utf8).write(to: sub.appendingPathComponent("b.png"))
        try await Task.sleep(for: .milliseconds(500))
        dir.touch("c.png")
        let url = await withTimeout(.seconds(3)) { await reader.next() }
        XCTAssertEqual(url?.lastPathComponent, "c.png")
        withExtendedLifetime(watcher) {}
    }

    func testReportsRename() async throws {
        let dir = TempDirectory()
        let old = dir.touch("x.png")
        // FSEvents can still deliver the creation of a file made just before the stream starts.
        try await Task.sleep(for: .seconds(1))
        let (watcher, reader) = try await start(dir)
        try FileManager.default.moveItem(at: old, to: dir.url.appendingPathComponent("y.png"))
        let url = await withTimeout(.seconds(3)) { await reader.next() }
        XCTAssertEqual(url?.lastPathComponent, "y.png")
        withExtendedLifetime(watcher) {}
    }

    func testStreamFinishesWhenWatcherIsReleased() async throws {
        let dir = TempDirectory()
        var watcher: FolderWatcher? = FolderWatcher(folder: dir.url)
        let reader = EventReader(watcher!.events())
        watcher = nil
        let result: URL?? = await withTimeout(.seconds(3)) { .some(await reader.next()) }
        XCTAssertEqual(result, .some(nil))
    }
}
