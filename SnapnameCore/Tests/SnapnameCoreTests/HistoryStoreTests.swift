import XCTest
@testable import SnapnameCore

final class HistoryStoreTests: XCTestCase {
    private func record(_ d: TempDirectory, _ i: Int) -> RenameRecord {
        .init(id: UUID(), originalURL: d.url.appendingPathComponent("\(i)"), renamedURL: d.url.appendingPathComponent("r\(i)"),
              addedTags: [], date: Date(timeIntervalSince1970: Double(i)))
    }

    func testAppendKeepsNewestTwenty() async throws {
        let d = TempDirectory(); let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        for i in 0..<25 { try await h.append(record(d, i)) }
        let r = await h.records(); XCTAssertEqual(r.count, 20); XCTAssertEqual(r.first?.originalURL.lastPathComponent, "24")
    }

    func testPersistsAcrossInstances() async throws {
        let d = TempDirectory(); let file = d.url.appendingPathComponent("h.json")
        let first = HistoryStore(fileURL: file)
        for i in 0..<3 { try await first.append(record(d, i)) }
        let expected = await first.records()
        let second = HistoryStore(fileURL: file)
        let actual = await second.records()
        XCTAssertEqual(actual, expected)
        XCTAssertEqual(actual.count, 3)
    }

    func testCorruptFileReadsAsEmpty() async throws {
        let d = TempDirectory(); let file = d.url.appendingPathComponent("h.json")
        try Data("not json".utf8).write(to: file)
        let h = HistoryStore(fileURL: file)
        let empty = await h.records(); XCTAssertTrue(empty.isEmpty)
        try await h.append(record(d, 1))
        let repaired = HistoryStore(fileURL: file)
        let count = await repaired.records().count; XCTAssertEqual(count, 1)
    }

    func testReplaceUpdatesRenamedURL() async throws {
        let d = TempDirectory(); let file = d.url.appendingPathComponent("h.json")
        let h = HistoryStore(fileURL: file); let rec = record(d, 1)
        try await h.append(rec)
        let newURL = d.url.appendingPathComponent("edited")
        try await h.replace(rec.id, renamedURL: newURL)
        let got = await HistoryStore(fileURL: file).records().first?.renamedURL
        XCTAssertEqual(got, newURL)
    }

    func testUndoRestoresNameAndRemovesTags() async throws {
        let d = TempDirectory(); let orig = d.touch("スクリーンショット 1.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        _ = try FileTagger.addTags(["slack"], to: renamed); try FileTagger.markProcessed(renamed)
        XCTAssertEqual(try renamed.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [], ["slack"])
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: ["slack"], date: .now)
        try await h.append(rec)
        let back = try await h.undo(id: rec.id)
        XCTAssertEqual(back.lastPathComponent, "スクリーンショット 1.png")
        XCTAssertEqual(try back.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [], [])
        XCTAssertFalse(FileTagger.isProcessed(back)); let left = await h.records(); XCTAssertTrue(left.isEmpty)
    }

    func testUndoWhenOriginalNameTakenKeepsRecord() async throws {
        let d = TempDirectory(); let orig = d.touch("shot.png", contents: Data("orig".utf8))
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        d.touch("shot.png", contents: Data("other".utf8))
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now)
        try await h.append(rec)
        do { _ = try await h.undo(id: rec.id); XCTFail("expected throw") } catch {
            XCTAssertEqual(error as? UndoError, .originalNameTaken)
        }
        let count = await h.records().count; XCTAssertEqual(count, 1)
        XCTAssertEqual(try Data(contentsOf: orig), Data("other".utf8))
        XCTAssertEqual(try Data(contentsOf: renamed), Data("orig".utf8))
    }

    func testUndoWhenRenamedFileGoneDropsRecord() async throws {
        let d = TempDirectory()
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: d.url.appendingPathComponent("o.png"),
                               renamedURL: d.url.appendingPathComponent("gone.png"), addedTags: [], date: .now)
        try await h.append(rec)
        do { _ = try await h.undo(id: rec.id); XCTFail("expected throw") } catch {
            XCTAssertEqual(error as? UndoError, .renamedFileMissing)
        }
        let left = await h.records(); XCTAssertTrue(left.isEmpty)
    }

    func testUndoWhenOriginalFolderGoneKeepsRecordAndFile() async throws {
        let d = TempDirectory()
        let sub = d.url.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let renamed = d.touch("x.png", contents: Data("keep".utf8))
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: sub.appendingPathComponent("o.png"), renamedURL: renamed, addedTags: [], date: .now)
        try await h.append(rec)
        try FileManager.default.removeItem(at: sub)
        do { _ = try await h.undo(id: rec.id); XCTFail("expected throw") } catch {
            XCTAssertEqual(error as? RenameError, .fileMissing)
        }
        let count = await h.records().count; XCTAssertEqual(count, 1)
        XCTAssertEqual(try Data(contentsOf: renamed), Data("keep".utf8))
    }
}
