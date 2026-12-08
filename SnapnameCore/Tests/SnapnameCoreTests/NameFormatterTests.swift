import XCTest
@testable import SnapnameCore

final class NameFormatterTests: XCTestCase {
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    let date = ISO8601DateFormatter().date(from: "2026-12-08T05:32:10Z")! // 東京 14:32

    func testFileNameDefaultShape() {
        let f = NameFormatter(options: NameOptions(), timeZone: tokyo)
        XCTAssertEqual(f.fileName(for: .init(slug: "slack-deploy-error-dialog", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"),
                       "2026-12-08_1432_slack-deploy-error-dialog.png")
    }
    func testFileNameTruncatesAtHyphen() {
        let f = NameFormatter(options: NameOptions(maxLength: 30), timeZone: tokyo)
        let name = f.fileName(for: .init(slug: "alpha-beta-gamma-delta", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png")!
        XCTAssertEqual(name, "2026-12-08_1432_alpha-beta.png")
        XCTAssertLessThanOrEqual(name.count, 30)
    }
    func testFileNameTruncatesByCharactersWithoutHyphen() {
        let f = NameFormatter(options: NameOptions(maxLength: 25), timeZone: tokyo)
        let name = f.fileName(for: .init(slug: "abcdefghijkl", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png")!
        XCTAssertEqual(name, "2026-12-08_1432_abcde.png")
        XCTAssertLessThanOrEqual(name.count, 25)
    }
    func testNoBudgetGivesNil() {
        let f = NameFormatter(options: NameOptions(maxLength: 20), timeZone: tokyo)
        XCTAssertNil(f.fileName(for: .init(slug: "abc", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"))
    }
    func testTruncatedSlugDoesNotEndWithHyphen() {
        let f = NameFormatter(options: NameOptions(includeTimestamp: false, maxLength: 8), timeZone: tokyo)
        // budget 4: "abc-" would end with a hyphen
        XCTAssertEqual(f.fileName(for: .init(slug: "abc-defgh", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"), "abc.png")
    }
    func testFileNameWithoutTimestamp() {
        let f = NameFormatter(options: NameOptions(includeTimestamp: false), timeZone: tokyo)
        XCTAssertEqual(f.fileName(for: .init(slug: "x-y", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "mov"), "x-y.mov")
    }
    func testBaseNameHasNoExtension() {
        let f = NameFormatter(options: NameOptions(), timeZone: tokyo)
        XCTAssertEqual(f.baseName(for: .init(slug: "x-y"), capturedAt: date, pathExtension: "png"), "2026-12-08_1432_x-y")
    }
    func testBaseNamePlusExtensionFitsMaxLength() {
        let f = NameFormatter(options: NameOptions(), timeZone: tokyo)
        let s = NameSuggestion(slug: String(repeating: "word-", count: 20) + "end")
        let base = f.baseName(for: s, capturedAt: date, pathExtension: "png")!
        XCTAssertLessThanOrEqual((base + ".png").count, 60)
        XCTAssertEqual(f.fileName(for: s, capturedAt: date, pathExtension: "png"), base + ".png")
    }
    func testLocalizedUsesSlugLocalized() {
        let f = NameFormatter(options: NameOptions(language: .localized), timeZone: tokyo)
        XCTAssertEqual(f.fileName(for: .init(slug: "deploy-error", slugLocalized: "デプロイ エラー", keywords: []), capturedAt: date, pathExtension: "png"),
                       "2026-12-08_1432_デプロイ-エラー.png")
    }
    func testLocalizedFallsBackToAsciiSlug() {
        let f = NameFormatter(options: NameOptions(language: .localized), timeZone: tokyo)
        XCTAssertEqual(f.fileName(for: .init(slug: "deploy-error", slugLocalized: "🎉", keywords: []), capturedAt: date, pathExtension: "png"),
                       "2026-12-08_1432_deploy-error.png")
    }
    func testEmptySlugGivesNil() {
        XCTAssertNil(NameFormatter(options: NameOptions()).fileName(for: .init(slug: "🎉", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"))
    }
    func testTagsEnglishOnlyDropsJapanese() {
        let s = NameSuggestion(slug: "a", slugLocalized: nil, keywords: ["Slack", "エラー", "slack", " deploy "])
        XCTAssertEqual(NameFormatter(options: NameOptions(language: .english)).tags(for: s), ["Slack", "deploy"])
        XCTAssertEqual(NameFormatter(options: NameOptions()).tags(for: s), ["Slack", "エラー", "deploy"])
    }
    func testTagsCappedAtEight() {
        let s = NameSuggestion(slug: "a", slugLocalized: nil, keywords: (1...12).map { "k\($0)" })
        XCTAssertEqual(NameFormatter(options: NameOptions()).tags(for: s).count, 8)
    }
    func testTimestampFormatCannotInjectPathSeparators() {
        let f = NameFormatter(options: NameOptions(timestampFormat: "yyyy/MM/dd"), timeZone: tokyo)
        let name = f.baseName(for: .init(slug: "a", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png")
        XCTAssertEqual(name, "20261208_a")
        let colon = NameFormatter(options: NameOptions(timestampFormat: "HH:mm"), timeZone: tokyo)
        XCTAssertEqual(colon.baseName(for: .init(slug: "a", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"), "1432_a")
    }

    func testTagsDropControlCharactersAndCapLength() {
        let formatter = NameFormatter(options: NameOptions(), timeZone: tokyo)
        let tags = formatter.tags(for: NameSuggestion(slug: "a", keywords: ["a\nb", String(repeating: "x", count: 200), "\u{7}"]))
        XCTAssertEqual(tags, ["ab", String(repeating: "x", count: 40)])
    }

    func testTimestampHelperStripsSlashAndColon() {
        let utc = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(NameFormatter.timestamp(format: "yyyy/MM/dd HH:mm", at: date, timeZone: utc), "19700101 0000")
        XCTAssertEqual(NameFormatter.timestamp(format: "", at: date, timeZone: utc), "")
    }
}
