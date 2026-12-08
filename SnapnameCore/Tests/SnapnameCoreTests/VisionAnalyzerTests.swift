import XCTest
@testable import SnapnameCore

final class VisionAnalyzerTests: XCTestCase {
    func testRecognizesEnglishAndJapaneseText() async throws {
        let d = TempDirectory()
        let url = FixtureImage.png(lines: ["Deploy failed", "デプロイに失敗しました"], in: d, name: "s.png")
        let a = try await VisionAnalyzer().analyze(fileAt: url)
        XCTAssertTrue(a.recognizedText.localizedCaseInsensitiveContains("deploy failed"))
        XCTAssertTrue(a.recognizedText.contains("デプロイ"))
        XCTAssertNil(a.appName)
        XCTAssertFalse(a.isScreenRecording)
    }

    func testTruncatesText() async throws {
        let d = TempDirectory()
        let url = FixtureImage.png(lines: ["Deploy failed on main", "Second line of text"], in: d, name: "s.png")
        let a = try await VisionAnalyzer(maxTextLength: 10).analyze(fileAt: url)
        XCTAssertFalse(a.recognizedText.isEmpty)
        XCTAssertLessThanOrEqual(a.recognizedText.count, 10)
    }

    func testReadsMovieFrames() async throws {
        let d = TempDirectory()
        let url = try await FixtureImage.movie(lines: ["Recording Demo"], in: d, name: "r.mov")
        let a = try await VisionAnalyzer().analyze(fileAt: url)
        XCTAssertTrue(a.recognizedText.localizedCaseInsensitiveContains("recording demo"))
        XCTAssertTrue(a.isScreenRecording)
    }
}

final class TextMergeTests: XCTestCase {
    typealias L = TextMerge.Line

    func testDenseLinesKeepOwnText() {
        // 行間 0.018、行の高さ 0.014
        let ja = (0..<4).map { L(text: "ja\($0)", box: CGRect(x: 0.1, y: 0.9 - 0.018 * CGFloat($0), width: 0.3, height: 0.014)) }
        let en = (0..<4).map { L(text: "en\($0)", box: CGRect(x: 0.1, y: 0.9 - 0.018 * CGFloat($0), width: 0.3, height: 0.014)) }
        XCTAssertEqual(TextMerge.merge(japaneseFirst: ja, englishFirst: en).map(\.text), ["en0", "en1", "en2", "en3"])
    }

    func testTwoColumnsAtSameYDoNotCross() {
        let left = CGRect(x: 0.05, y: 0.5, width: 0.3, height: 0.02)
        let right = CGRect(x: 0.55, y: 0.5, width: 0.3, height: 0.02)
        let merged = TextMerge.merge(
            japaneseFirst: [L(text: "ja-right", box: right), L(text: "ja-left", box: left)],
            englishFirst: [L(text: "en-left", box: left), L(text: "en-right", box: right)])
        XCTAssertEqual(merged.map(\.text), ["en-left", "en-right"])
    }

    func testJapaneseLinesAreKeptAndUnmatchedFallsBack() {
        let box = CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.02)
        let far = CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.02)
        let merged = TextMerge.merge(
            japaneseFirst: [L(text: "デプロイ", box: box), L(text: "Abc", box: far)],
            englishFirst: [L(text: "Other", box: box)])
        XCTAssertEqual(merged.map(\.text), ["デプロイ", "Abc"])
    }
}
