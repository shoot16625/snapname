import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import SnapnameCore

final class PhotoKeywordFallbackTests: XCTestCase {
    func testPhotoWithNothingToGoOnIsCalledPhoto() async throws {
        let s = try await KeywordGenerator().suggest(
            for: ImageAnalysis(recognizedText: "", labels: [], isPhoto: true), imageURL: URL(fileURLWithPath: "/dev/null"))
        XCTAssertEqual(s.slug, "photo")
    }

    func testScreenshotWithNothingIsStillCalledScreenshot() async throws {
        let s = try await KeywordGenerator().suggest(
            for: ImageAnalysis(recognizedText: "", labels: []), imageURL: URL(fileURLWithPath: "/dev/null"))
        XCTAssertEqual(s.slug, "screenshot")
    }
}

final class PlaceIsOptInTests: XCTestCase {
    /// Only a caller that asks for places gets them: a GPS photo through the default Snapnamer has none.
    func testSnapnamerLooksUpNoPlaceUnlessGivenALookup() async throws {
        let d = TempDirectory()
        let gen = MockGenerator(name: "m", result: .success(NameSuggestion(slug: "wine-bar")))
        let plan = try await Snapnamer(
            analyzer: StubAnalyzer(), chain: GeneratorChain(generators: [gen]), options: .init(language: .english),
            timeZone: TimeZone(identifier: "Asia/Tokyo")!
        ).plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_wine-bar.jpg")
    }
}

final class ServerImageTests: XCTestCase {
    func testJPEGAndPNGAreSentAsTheyAre() throws {
        let d = TempDirectory()
        let jpeg = PhotoFixture.jpeg(in: d)
        let png = FixtureImage.png(lines: ["x"], in: d, name: "a.png")
        let j = try XCTUnwrap(ServerImage.prepare(jpeg))
        XCTAssertEqual(j.mimeType, "image/jpeg"); XCTAssertEqual(j.data, try Data(contentsOf: jpeg))
        let p = try XCTUnwrap(ServerImage.prepare(png))
        XCTAssertEqual(p.mimeType, "image/png"); XCTAssertEqual(p.data, try Data(contentsOf: png))
    }

    /// Local model servers decode JPEG and PNG, not an iPhone's HEIC.
    func testHEICIsConvertedToJPEG() throws {
        let d = TempDirectory()
        let heic = d.url.appendingPathComponent("IMG_1234.HEIC")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(heic as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, FixtureImage.cgImage(lines: ["x"]), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let img = try XCTUnwrap(ServerImage.prepare(heic))
        XCTAssertEqual(img.mimeType, "image/jpeg")
        XCTAssertEqual(Array(img.data.prefix(2)), [0xFF, 0xD8])
    }

    func testNotAnImageGivesNothing() {
        let d = TempDirectory()
        XCTAssertNil(ServerImage.prepare(d.touch("notes.txt")))
    }
}
