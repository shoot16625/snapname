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
    }
}
