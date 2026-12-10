import Synchronization
import XCTest
@testable import SnapnameCore

private actor EventCollector {
    private var events: [PipelineEvent] = []
    private var finished = false

    init(_ stream: AsyncStream<PipelineEvent>) {
        Task { [weak self] in
            for await event in stream { await self?.add(event) }
            await self?.markFinished()
        }
    }

    private func add(_ e: PipelineEvent) { events.append(e) }
    private func markFinished() { finished = true }

    func next(_ index: Int) async -> PipelineEvent? {
        await withTimeout(.seconds(10)) { [self] in
            while true {
                if let e = await self.event(at: index) { return e }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }
    private func event(at i: Int) -> PipelineEvent? { i < events.count ? events[i] : nil }
    var count: Int { events.count }
    var isFinished: Bool { finished }
}

final class WatchPipelineTests: XCTestCase {
    private let shot = "スクリーンショット 2026-12-08 14.32.10.png"

    /// Like macOS: a screenshot carries the screen-capture attribute, which survives a rename.
    @discardableResult
    private func screenshot(_ dir: TempDirectory, _ name: String) -> URL {
        let url = dir.touch(name)
        let plist = try! PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        try! ExtendedAttributes.set("com.apple.metadata:kMDItemIsScreenCapture", plist, at: url)
        return url
    }

    private struct Rig {
        let dir: TempDirectory
        let source: ManualEventSource
        let pipeline: WatchPipeline
        let history: HistoryStore
        let historyDir: TempDirectory
    }

    private func rig(
        before: [String] = [],
        includeScreenRecordings: Bool = true,
        includePhotos: Bool = false,
        waitForWrite: @escaping @Sendable (URL) async -> Bool = { _ in true },
        appName: @escaping @Sendable (Date) async -> String? = { _ in "Slack" }
    ) -> Rig {
        let dir = TempDirectory()
        for name in before { screenshot(dir, name) }
        let historyDir = TempDirectory()
        let history = HistoryStore(fileURL: historyDir.url.appendingPathComponent("history.json"))
        let gen = MockGenerator(name: "mock", result: .success(NameSuggestion(slug: "deploy-error", keywords: ["slack"])))
        let snapnamer = Snapnamer(
            analyzer: StubAnalyzer(), chain: GeneratorChain(generators: [gen]), options: .init(),
            timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        let source = ManualEventSource()
        let pipeline = WatchPipeline(
            folder: dir.url, source: source, snapnamer: snapnamer,
            filter: CaptureFilter(includeScreenRecordings: includeScreenRecordings, includePhotos: includePhotos),
            history: history,
            appName: appName, waitForWrite: waitForWrite)
        return Rig(dir: dir, source: source, pipeline: pipeline, history: history, historyDir: historyDir)
    }

    private func renamed(_ e: PipelineEvent?, file: StaticString = #filePath, line: UInt = #line) -> RenameRecord? {
        guard case .renamed(let r) = e else { XCTFail("expected .renamed, got \(String(describing: e))", file: file, line: line); return nil }
        return r
    }

    private func assertSkipped(_ e: PipelineEvent?, _ reason: SkipReason, file: StaticString = #filePath, line: UInt = #line) {
        guard case .skipped(_, let r) = e else { XCTFail("expected .skipped, got \(String(describing: e))", file: file, line: line); return }
        XCTAssertEqual(r, reason, file: file, line: line)
    }

    /// A photo copied in place is still being written when its event arrives: its metadata is not readable
    /// yet, so it must be judged again once the write is done.
    func testPhotoStillBeingWrittenIsJudgedAfterTheWrite() async throws {
        let full = TempDirectory()
        let photo = PhotoFixture.jpeg(in: full)
        let r = rig(includePhotos: true, waitForWrite: { url in
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.copyItem(at: photo, to: url)
            return true
        })
        let events = EventCollector(await r.pipeline.start())
        let url = r.dir.touch("IMG_1234.jpg")  // empty: the copy has only just started
        r.source.send(url)
        let record = renamed(await events.next(0))
        XCTAssertTrue(record?.renamedURL.lastPathComponent.hasSuffix("_deploy-error.jpg") ?? false)
    }

    func testNewScreenshotIsRenamedAndRecorded() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        let url = screenshot(r.dir, shot)
        r.source.send(url)
        let record = renamed(await events.next(0))
        XCTAssertTrue(record?.renamedURL.lastPathComponent.hasSuffix("_deploy-error.png") ?? false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record!.renamedURL.path))
        let saved = await r.history.records()
        XCTAssertEqual(saved.map(\.id), [record!.id])
    }

    func testExistingFilesAreIgnored() async throws {
        let r = rig(before: [shot])
        let events = EventCollector(await r.pipeline.start())
        // FSEvents can replay a creation from just before start; the snapshot protects it.
        r.source.send(r.dir.url.appendingPathComponent(shot))
        assertSkipped(await events.next(0), .alreadyProcessed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: r.dir.url.appendingPathComponent(shot).path))
        let saved = await r.history.records()
        XCTAssertTrue(saved.isEmpty)
    }

    func testRenamedFileIsNotProcessedAgain() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        r.source.send(screenshot(r.dir, shot))
        let record = renamed(await events.next(0))
        r.source.send(record!.renamedURL)
        assertSkipped(await events.next(1), .alreadyProcessed)
    }

    func testUndoneFileIsNotProcessedAgain() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        r.source.send(screenshot(r.dir, shot))
        let record = renamed(await events.next(0))!
        let restored = try await r.history.undo(id: record.id)
        r.source.send(restored)
        assertSkipped(await events.next(1), .alreadyProcessed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: restored.path))
    }

    func testPausedEventsAreDropped() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        await r.pipeline.setPaused(true)
        let during = screenshot(r.dir, shot)
        r.source.send(during)
        try await Task.sleep(for: .milliseconds(300)) // let the pipeline receive (and drop) it
        await r.pipeline.setPaused(false)
        // Even if the same URL arrives again after resuming, the file is remembered, not processed.
        r.source.send(during)
        assertSkipped(await events.next(0), .alreadyProcessed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: during.path))

        // New files after resuming are processed, and the dropped one produced nothing before.
        r.source.send(screenshot(r.dir, "スクリーンショット 2026-12-08 15.00.00.png"))
        _ = renamed(await events.next(1))
        let count = await events.count
        XCTAssertEqual(count, 2)
    }

    /// macOS writes a recording in place and the QuickTime author only exists once it is finished,
    /// so a movie that is not recognised yet must be re-checked after the write completes.
    func testRecordingRecognisedOnlyAfterWriteCompletesIsProcessed() async throws {
        let r = rig(waitForWrite: { url in
            try? FileManager.default.removeItem(at: url)
            try? await MovieFixture.write(to: url, author: "ReplayKitRecording")
            return true
        })
        let events = EventCollector(await r.pipeline.start())
        let url = r.dir.touch("ss_ 2026-12-08 17.38.15.mov")
        r.source.send(url)
        let event = await events.next(0)
        if case .skipped(_, let reason) = event { XCTAssertNotEqual(reason, .notScreenCapture) }
    }

    func testVanishedFileIsSkipped() async throws {
        let r = rig(waitForWrite: { $0.lastPathComponent.contains("14.32.10") ? false : true })
        let events = EventCollector(await r.pipeline.start())
        r.source.send(screenshot(r.dir, shot))
        r.source.send(screenshot(r.dir, "スクリーンショット 2026-12-08 15.00.00.png"))
        assertSkipped(await events.next(0), .missing)
        _ = renamed(await events.next(1))
    }

    func testNonScreenshotIsLeftAlone() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        let notes = r.dir.touch("notes.png")
        r.source.send(notes)
        assertSkipped(await events.next(0), .notScreenCapture)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testUsesAppAtCaptureTime() async throws {
        let seen = Mutex<[Date]>([])
        let r = rig(appName: { date in seen.withLock { $0.append(date) }; return "Slack" })
        let events = EventCollector(await r.pipeline.start())
        let url = screenshot(r.dir, shot)
        let created = try XCTUnwrap(url.resourceValues(forKeys: [.creationDateKey]).creationDate)
        r.source.send(url)
        _ = renamed(await events.next(0))
        XCTAssertEqual(seen.withLock { $0 }, [created])
    }

    func testProcessExistingRenamesConfirmedFiles() async throws {
        let r = rig(before: [shot])
        let events = EventCollector(await r.pipeline.start())
        let unprocessed = await r.pipeline.unprocessedCaptures()
        XCTAssertEqual(unprocessed.map(\.lastPathComponent), [shot])
        let results = EventCollector(await r.pipeline.processExisting(unprocessed))
        _ = renamed(await results.next(0))
        try await Task.sleep(for: .milliseconds(100))
        let streamed = await events.count
        XCTAssertEqual(streamed, 0)
        let remaining = await r.pipeline.unprocessedCaptures()
        XCTAssertTrue(remaining.isEmpty)
        let finished = await withTimeout(.seconds(5)) { () async -> Bool? in
            while !(await results.isFinished) { try? await Task.sleep(for: .milliseconds(10)) }
            return true
        }
        XCTAssertEqual(finished, true)
    }

    /// Files the user renamed by hand keep the screen-capture attribute, but bulk processing leaves them alone.
    func testUnprocessedCapturesSkipsHandRenamedFiles() async throws {
        let r = rig(before: [shot, "利用開始日.png", "ISO-27001.png", "ss_ 2026-12-08 17.04.33 (2).png"])
        _ = await r.pipeline.start()
        let unprocessed = await r.pipeline.unprocessedCaptures()
        XCTAssertEqual(Set(unprocessed.map(\.lastPathComponent)), [shot, "ss_ 2026-12-08 17.04.33 (2).png"])
    }

    func testProcessExistingSkipsHandRenamedFiles() async throws {
        let r = rig()
        _ = await r.pipeline.start()
        let url = screenshot(r.dir, "会員情報.png")
        let results = EventCollector(await r.pipeline.processExisting([url]))
        assertSkipped(await results.next(0), .renamedByUser)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testStreamFinishesWhenSourceFinishes() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        r.source.finish()
        let finished = await withTimeout(.seconds(5)) { () async -> Bool? in
            while !(await events.isFinished) { try? await Task.sleep(for: .milliseconds(10)) }
            return true
        }
        XCTAssertEqual(finished, true)
    }

    private func setCreationDate(_ date: Date, of url: URL) throws {
        var u = url
        var values = URLResourceValues()
        values.creationDate = date
        try u.setResourceValues(values)
    }

    /// Like Preview's safe-save: the edited file is a new inode, but keeps the old creation date.
    func testFileCreatedBeforeWatchingIsIgnoredEvenAsNewInode() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        let url = screenshot(r.dir, shot)
        try setCreationDate(Date().addingTimeInterval(-3600), of: url)
        r.source.send(url)
        assertSkipped(await events.next(0), .existedBeforeWatching)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    /// AirDrop keeps a photo's creation date (when it was taken), but the photo arrived just now.
    func testAirDroppedPhotoWithOldCreationDateIsRenamed() async throws {
        let full = TempDirectory()
        let photo = PhotoFixture.jpeg(in: full)
        let r = rig(includePhotos: true)
        let events = EventCollector(await r.pipeline.start())
        let url = r.dir.url.appendingPathComponent("IMG_7559.jpg")
        try FileManager.default.copyItem(at: photo, to: url)
        try setCreationDate(Date().addingTimeInterval(-9 * 86400), of: url)
        r.source.send(url)
        let record = renamed(await events.next(0))
        XCTAssertTrue(record?.renamedURL.lastPathComponent.hasSuffix("_deploy-error.jpg") ?? false)
    }

    func testFileCreatedBeforeResumeIsIgnored() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        await r.pipeline.setPaused(true)
        await r.pipeline.setPaused(false)
        let url = screenshot(r.dir, shot)
        try setCreationDate(Date().addingTimeInterval(-60), of: url)
        r.source.send(url)
        assertSkipped(await events.next(0), .existedBeforeWatching)
    }

    func testProcessExistingIgnoresCreationDate() async throws {
        let r = rig()
        _ = await r.pipeline.start()
        let url = screenshot(r.dir, shot)
        try setCreationDate(Date().addingTimeInterval(-3600), of: url)
        let results = EventCollector(await r.pipeline.processExisting([url]))
        _ = renamed(await results.next(0))
    }

    /// Even without the processed mark (e.g. the xattr could not be written), a renamed file is not renamed again.
    func testRenamedFileWithoutMarkIsNotProcessedAgain() async throws {
        let r = rig()
        let events = EventCollector(await r.pipeline.start())
        r.source.send(screenshot(r.dir, shot))
        let record = renamed(await events.next(0))!
        try FileTagger.clearProcessed(record.renamedURL)
        r.source.send(record.renamedURL)
        assertSkipped(await events.next(1), .alreadyProcessed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.renamedURL.path))
    }

    func testUpdateAppliesToFilesHandledAfterwards() async throws {
        let r = rig(includeScreenRecordings: false)
        let events = EventCollector(await r.pipeline.start())
        r.source.send(screenshot(r.dir, "画面収録 2026-12-08 14.32.10.mov"))
        assertSkipped(await events.next(0), .recordingDisabled)
        let gen = MockGenerator(name: "mock", result: .success(NameSuggestion(slug: "demo", keywords: [])))
        await r.pipeline.update(
            snapnamer: Snapnamer(analyzer: StubAnalyzer(), chain: GeneratorChain(generators: [gen]), options: .init(),
                                 timeZone: TimeZone(identifier: "Asia/Tokyo")!),
            filter: CaptureFilter(includeScreenRecordings: true))
        r.source.send(r.dir.url.appendingPathComponent("画面収録 2026-12-08 14.32.10.mov"))
        let record = renamed(await events.next(1))
        XCTAssertTrue(record?.renamedURL.lastPathComponent.hasSuffix("_demo.mov") ?? false)
    }
}
