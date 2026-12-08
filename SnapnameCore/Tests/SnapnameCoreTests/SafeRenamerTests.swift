import XCTest
@testable import SnapnameCore

final class SafeRenamerTests: XCTestCase {
    func testRenameMovesFile() throws {
        let d = TempDirectory(); let src = d.touch("スクリーンショット 1.png")
        let out = try SafeRenamer.rename(src, toBaseName: "a-b", pathExtension: "png")
        XCTAssertEqual(out.lastPathComponent, "a-b.png")
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
    }

    func testRenameNeverOverwritesExisting() throws {
        let d = TempDirectory()
        let existing = d.touch("a-b.png", contents: Data("keep".utf8)); _ = d.touch("a-b-2.png")
        let out = try SafeRenamer.rename(d.touch("src.png"), toBaseName: "a-b", pathExtension: "png")
        XCTAssertEqual(out.lastPathComponent, "a-b-3.png")
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
    }

    func testRenameMissingSourceThrows() {
        let d = TempDirectory()
        XCTAssertThrowsError(try SafeRenamer.rename(d.url.appendingPathComponent("nope.png"), toBaseName: "x", pathExtension: "png")) {
            XCTAssertEqual($0 as? RenameError, .fileMissing)
        }
    }

    func testRenameToSameNameIsNoop() throws {
        let d = TempDirectory(); let src = d.touch("x.png")
        XCTAssertEqual(try SafeRenamer.rename(src, toBaseName: "x", pathExtension: "png"), src)
    }

    func testEmptyExtensionHasNoDot() throws {
        let d = TempDirectory()
        let out = try SafeRenamer.rename(d.touch("src"), toBaseName: "a", pathExtension: "")
        XCTAssertEqual(out.lastPathComponent, "a")
    }

    func testExhaustedLeavesSourceAndExistingUntouched() throws {
        let d = TempDirectory()
        d.touch("a.png", contents: Data("keep".utf8))
        for n in 2...99 { d.touch("a-\(n).png", contents: Data("keep".utf8)) }
        let src = d.touch("src.png", contents: Data("src".utf8))
        XCTAssertThrowsError(try SafeRenamer.rename(src, toBaseName: "a", pathExtension: "png")) {
            XCTAssertEqual($0 as? RenameError, .exhausted)
        }
        XCTAssertEqual(try Data(contentsOf: src), Data("src".utf8))
        XCTAssertEqual(try Data(contentsOf: d.url.appendingPathComponent("a-99.png")), Data("keep".utf8))
    }
}

final class SafeRenamerExactTests: XCTestCase {
    func testRenameExactMovesFile() throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        let dst = d.url.appendingPathComponent("b.png")
        try SafeRenamer.renameExact(src, to: dst)
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.path))
    }

    func testRenameExactRefusesToOverwrite() throws {
        let d = TempDirectory(); let src = d.touch("a.png", contents: Data("src".utf8))
        let dst = d.touch("b.png", contents: Data("keep".utf8))
        XCTAssertThrowsError(try SafeRenamer.renameExact(src, to: dst)) {
            XCTAssertEqual($0 as? RenameError, .system(EEXIST))
        }
        XCTAssertEqual(try Data(contentsOf: dst), Data("keep".utf8))
        XCTAssertEqual(try Data(contentsOf: src), Data("src".utf8))
    }

    func testRenameExactMissingSourceThrows() {
        let d = TempDirectory()
        XCTAssertThrowsError(try SafeRenamer.renameExact(d.url.appendingPathComponent("no.png"), to: d.url.appendingPathComponent("b.png"))) {
            XCTAssertEqual($0 as? RenameError, .fileMissing)
        }
    }

    func testRejectsInvalidBaseNames() throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        for bad in ["a/b", "..", ".", "", "a\0b"] {
            XCTAssertThrowsError(try SafeRenamer.rename(src, toBaseName: bad, pathExtension: "png"), bad) {
                XCTAssertEqual($0 as? RenameError, .invalidName)
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), ["a.png"])
    }

    func testRenameExactRejectsInvalidDestinationNames() throws {
        let d = TempDirectory(); let src = d.touch("a.png")
        for bad in ["..", "a\0b"] {
            let dst = d.url.appendingPathComponent("sub").deletingLastPathComponent().appendingPathComponent(bad)
            XCTAssertThrowsError(try SafeRenamer.renameExact(src, to: dst), bad) {
                XCTAssertEqual($0 as? RenameError, .invalidName)
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), ["a.png"])
    }
}
