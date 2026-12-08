import XCTest
@testable import SnapnameCore

final class SlugTests: XCTestCase {
    func testAsciiLowercasesAndHyphenates() { XCTAssertEqual(Slug.ascii("Slack Deploy  Error!"), "slack-deploy-error") }
    func testAsciiStripsDiacritics() { XCTAssertEqual(Slug.ascii("Café Menü"), "cafe-menu") }
    func testAsciiDropsJapanese() { XCTAssertEqual(Slug.ascii("エラー error 画面"), "error") }
    func testSlugStripsPathSeparators() {
        XCTAssertEqual(Slug.ascii("../../etc/passwd"), "etc-passwd")
        XCTAssertEqual(Slug.localized("../秘密/メモ:1"), "秘密メモ1")
    }
    func testAsciiEmptyForEmojiOnly() { XCTAssertEqual(Slug.ascii("🎉🎉"), "") }
    func testLocalizedKeepsJapaneseAndCollapsesSpaces() { XCTAssertEqual(Slug.localized("  デプロイ   エラー 🎉 "), "デプロイ-エラー") }
    func testLocalizedTrimsLeadingDot() { XCTAssertEqual(Slug.localized(".隠し"), "隠し") }
    func testLocalizedStripsFormatCharacters() {
        XCTAssertEqual(Slug.localized("abc\u{202E}gnp.exe"), "abcgnp.exe")
        XCTAssertEqual(Slug.localized("a\u{200B}b"), "ab")
    }
}
