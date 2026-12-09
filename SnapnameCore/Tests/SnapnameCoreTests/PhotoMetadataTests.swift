import XCTest
@testable import SnapnameCore

final class PhotoMetadataTests: XCTestCase {
    func testReadsCameraMakeDateAndGPS() throws {
        let d = TempDirectory()
        let m = try XCTUnwrap(PhotoMetadata.read(PhotoFixture.jpeg(in: d)))
        XCTAssertEqual(m.takenAt, ISO8601DateFormatter().date(from: "2026-12-09T10:29:00Z"))
        XCTAssertEqual(try XCTUnwrap(m.latitude), 35.6467, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(m.longitude), 139.7101, accuracy: 0.0001)
    }

    func testSouthAndWestAreNegative() throws {
        let d = TempDirectory()
        let url = PhotoFixture.jpeg(in: d, gps: .init(latitude: -33.86, longitude: -70.65))
        let m = try XCTUnwrap(PhotoMetadata.read(url))
        XCTAssertEqual(try XCTUnwrap(m.latitude), -33.86, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(m.longitude), -70.65, accuracy: 0.0001)
    }

    func testModelAloneIsEnough() {
        let d = TempDirectory()
        XCTAssertNotNil(PhotoMetadata.read(PhotoFixture.jpeg(in: d, make: nil)))
    }

    func testPhotoWithoutDateOrGPS() throws {
        let d = TempDirectory()
        let m = try XCTUnwrap(PhotoMetadata.read(PhotoFixture.jpeg(in: d, taken: nil, offset: nil, gps: nil)))
        XCTAssertNil(m.takenAt)
        XCTAssertNil(m.latitude)
    }

    func testImageWithoutCameraIsNotAPhoto() {
        let d = TempDirectory()
        XCTAssertNil(PhotoMetadata.read(FixtureImage.png(lines: ["x"], in: d, name: "a.png")))
        XCTAssertNil(PhotoMetadata.read(PhotoFixture.jpeg(in: d, name: "b.jpg", make: nil, model: nil)))
    }

    func testMovieIsNotAPhoto() async throws {
        let d = TempDirectory()
        let movie = try await FixtureImage.movie(lines: ["x"], in: d, name: "IMG_1.mov")
        XCTAssertNil(PhotoMetadata.read(movie))
    }

    /// A capture macOS marked as a screenshot stays a screenshot, whatever metadata it carries.
    func testMarkedScreenCaptureIsNotAPhoto() throws {
        let d = TempDirectory()
        let url = PhotoFixture.jpeg(in: d)
        let value = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        try ExtendedAttributes.set(ScreenCaptureDetector.attribute, value, at: url)
        XCTAssertNil(PhotoMetadata.read(url))
    }
}
