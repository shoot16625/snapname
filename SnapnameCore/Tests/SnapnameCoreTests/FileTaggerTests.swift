import XCTest
@testable import SnapnameCore

final class FileTaggerTests: XCTestCase {
    func testAddTagsKeepsExistingAndReturnsAdded() throws {
        let d = TempDirectory(); var url = d.touch("a.png")
        var v = URLResourceValues(); v.tagNames = ["仕事"]; try url.setResourceValues(v)
        XCTAssertEqual(try FileTagger.addTags(["仕事", "slack"], to: url), ["slack"])
        XCTAssertEqual(Set(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []), ["仕事", "slack"])
    }

    func testRemoveTagsLeavesOthers() throws {
        let d = TempDirectory(); var url = d.touch("a.png")
        var v = URLResourceValues(); v.tagNames = ["仕事", "slack"]; try url.setResourceValues(v)
        try FileTagger.removeTags(["slack"], from: url)
        XCTAssertEqual(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [], ["仕事"])
    }

    func testProcessedMarkRoundTrip() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        XCTAssertFalse(FileTagger.isProcessed(url)); try FileTagger.markProcessed(url)
        XCTAssertTrue(FileTagger.isProcessed(url)); try FileTagger.clearProcessed(url)
        XCTAssertFalse(FileTagger.isProcessed(url))
    }

    func testClearProcessedWithoutMarkSucceeds() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        XCTAssertNoThrow(try FileTagger.clearProcessed(url))
    }

    func testSpotlightKeywordsWrittenAsPlist() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        try FileTagger.writeSpotlightKeywords(["slack", "エラー"], to: url)
        let data = try XCTUnwrap(ExtendedAttributes.get("com.apple.metadata:kMDItemKeywords", at: url))
        XCTAssertEqual(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String], ["slack", "エラー"])
    }

    func testSpotlightKeywordsMergeWithExistingCaseInsensitively() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        let existing = try PropertyListSerialization.data(fromPropertyList: ["Invoice"], format: .binary, options: 0)
        try ExtendedAttributes.set("com.apple.metadata:kMDItemKeywords", existing, at: url)
        try FileTagger.writeSpotlightKeywords(["slack", "invoice"], to: url)
        let data = try XCTUnwrap(ExtendedAttributes.get("com.apple.metadata:kMDItemKeywords", at: url))
        XCTAssertEqual(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String], ["Invoice", "slack"])
    }

    func testAddTagsIgnoresCase() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        _ = try FileTagger.addTags(["Slack"], to: url)
        XCTAssertEqual(try FileTagger.addTags(["slack", "error"], to: url), ["error"])
    }
}

final class FileTaggerKeywordTests: XCTestCase {
    func testWriteReturnsOnlyNewKeywordsAndRemoveIsCaseInsensitive() throws {
        let d = TempDirectory(); let url = d.touch("a.png")
        XCTAssertEqual(try FileTagger.writeSpotlightKeywords(["Invoice"], to: url), ["Invoice"])
        XCTAssertEqual(try FileTagger.writeSpotlightKeywords(["invoice", "slack"], to: url), ["slack"])
        try FileTagger.removeSpotlightKeywords(["SLACK"], from: url)
        let data = try XCTUnwrap(ExtendedAttributes.get(FileTagger.keywordsAttribute, at: url))
        XCTAssertEqual(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String], ["Invoice"])
        try FileTagger.removeSpotlightKeywords(["invoice"], from: url)
        XCTAssertNil(ExtendedAttributes.get(FileTagger.keywordsAttribute, at: url))
    }
}
