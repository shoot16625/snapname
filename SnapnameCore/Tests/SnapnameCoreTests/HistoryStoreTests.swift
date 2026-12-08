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
        XCTAssertTrue(FileTagger.isProcessed(back)); let left = await h.records(); XCTAssertTrue(left.isEmpty)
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

    /// Creates the replacement before deleting the original so the two cannot share an inode.
    private func swapInDifferentFile(at url: URL, in d: TempDirectory) throws {
        let other = d.touch("other-file")
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: other, to: url)
    }

    func testUndoRefusesDifferentFile() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now,
                               fileID: FileTagger.fileIdentifier(of: renamed))
        try await h.append(rec)
        try swapInDifferentFile(at: renamed, in: d)
        do { _ = try await h.undo(id: rec.id); XCTFail("expected throw") } catch { XCTAssertEqual(error as? UndoError, .fileChanged) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orig.path))
        let n = await h.records().count; XCTAssertEqual(n, 1)
    }

    func testUndoKeepsProcessedMark() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        try FileTagger.markProcessed(renamed)
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now,
                               fileID: FileTagger.fileIdentifier(of: renamed))
        try await h.append(rec)
        let back = try await h.undo(id: rec.id)
        XCTAssertEqual(back, orig)
        XCTAssertTrue(FileTagger.isProcessed(orig))
    }

    func testUndoRemovesAddedKeywordsOnly() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        try FileTagger.writeSpotlightKeywords(["Invoice"], to: orig)
        let gen = MockGenerator(name: "mock", result: .success(NameSuggestion(slug: "deploy", keywords: ["slack", "invoice"])))
        let snap = Snapnamer(analyzer: StubAnalyzer(), chain: GeneratorChain(generators: [gen]), options: .init())
        let rec = try await snap.process(fileAt: orig, appName: nil)
        XCTAssertEqual(rec.addedKeywords, ["slack"])
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        try await h.append(rec)
        let back = try await h.undo(id: rec.id)
        let data = try XCTUnwrap(ExtendedAttributes.get(FileTagger.keywordsAttribute, at: back))
        XCTAssertEqual(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String], ["Invoice"])
    }

    func testRenameEditsNameAndUpdatesRecord() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now,
                               fileID: FileTagger.fileIdentifier(of: renamed))
        try await h.append(rec)
        let url = try await h.rename(id: rec.id, toBaseName: "deploy failed")
        XCTAssertEqual(url.lastPathComponent, "deploy-failed.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let got = await h.records().first?.renamedURL; XCTAssertEqual(got, url)
    }

    func testRenameDropsTypedExtensionMatchingTheFile() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now)
        try await h.append(rec)
        let url = try await h.rename(id: rec.id, toBaseName: "invoice.png")
        XCTAssertEqual(url.lastPathComponent, "invoice.png")
        let again = try await h.rename(id: rec.id, toBaseName: "receipt.PNG")
        XCTAssertEqual(again.lastPathComponent, "receipt.png")
    }

    func testRenameRejectsEmptyName() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now)
        try await h.append(rec)
        do { _ = try await h.rename(id: rec.id, toBaseName: "///"); XCTFail("expected throw") } catch {
            XCTAssertEqual(error as? RenameError, .invalidName)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
    }

    func testRenameRefusesDifferentFile() async throws {
        let d = TempDirectory(); let orig = d.touch("a.png")
        let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
        let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
        let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: [], date: .now,
                               fileID: FileTagger.fileIdentifier(of: renamed))
        try await h.append(rec)
        try swapInDifferentFile(at: renamed, in: d)
        do { _ = try await h.rename(id: rec.id, toBaseName: "new"); XCTFail("expected throw") } catch {
            XCTAssertEqual(error as? UndoError, .fileChanged)
        }
    }

    func testOldRecordWithoutNewFieldsDecodes() throws {
        let json = #"[{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","originalURL":"file:///a.png","renamedURL":"file:///b.png","addedTags":["x"],"date":"2026-01-01T00:00:00Z"}]"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let r = try decoder.decode([RenameRecord].self, from: Data(json.utf8))
        XCTAssertNil(r[0].fileID); XCTAssertNil(r[0].addedKeywords)
    }
}
