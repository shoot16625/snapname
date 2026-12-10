import XCTest
@testable import SnapnameCore

final class PlaceInNameTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let date = ISO8601DateFormatter().date(from: "2026-12-09T10:29:00Z")!

    private func name(_ slug: String, place: String?, language: NameLanguage = .english, maxLength: Int = 60) -> String? {
        NameFormatter(options: NameOptions(language: language, maxLength: maxLength), timeZone: tokyo)
            .fileName(for: NameSuggestion(slug: slug, slugLocalized: "ワインバー"), capturedAt: date, pathExtension: "heic", place: place)
    }

    func testPlaceGoesBetweenTimestampAndSlug() {
        XCTAssertEqual(name("wine-bar", place: "Ebisu"), "2026-12-09_1929_ebisu_wine-bar.heic")
        XCTAssertEqual(name("wine-bar", place: "Shibuya City"), "2026-12-09_1929_shibuya-city_wine-bar.heic")
    }

    func testNoPlaceKeepsTheOldShape() {
        XCTAssertEqual(name("wine-bar", place: nil), "2026-12-09_1929_wine-bar.heic")
        XCTAssertEqual(name("wine-bar", place: "  "), "2026-12-09_1929_wine-bar.heic")
    }

    func testJapanesePlaceKeptForLocalized() {
        XCTAssertEqual(name("wine-bar", place: "恵比寿", language: .localized), "2026-12-09_1929_恵比寿_ワインバー.heic")
    }

    func testPlaceDroppedWhenNoRoom() {
        // 16 (timestamp_) + 5 (.heic) of 41 leaves 20: "ebisu_" leaves 14 for the subject → kept;
        // "minato-city-tokyo_" would leave 2 (< 8) → dropped.
        XCTAssertEqual(name("wine-glasses", place: "Ebisu", maxLength: 41), "2026-12-09_1929_ebisu_wine-glasses.heic")
        XCTAssertEqual(name("wine-glasses", place: "Minato City Tokyo", maxLength: 41), "2026-12-09_1929_wine-glasses.heic")
    }
}

private final class StubPlaces: PlaceLookup, @unchecked Sendable {
    var answer: PhotoPlace?
    var calls: [(Double, Double, NameLanguage)] = []
    init(_ answer: String?, tags: [String]? = nil) { self.answer = answer.map { PhotoPlace(name: $0, tags: tags) } }
    func place(latitude: Double, longitude: Double, language: NameLanguage) async -> PhotoPlace? {
        calls.append((latitude, longitude, language))
        return answer
    }
}

private final class CapturingGenerator: NameGenerator, @unchecked Sendable {
    let name = "capture"
    var seen: ImageAnalysis?
    func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion {
        seen = analysis
        return NameSuggestion(slug: "wine-bar", keywords: ["wine"])
    }
}

final class PhotoSnapnamerTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func snapnamer(_ gen: CapturingGenerator, places: StubPlaces?, language: NameLanguage = .english) -> Snapnamer {
        Snapnamer(
            analyzer: StubAnalyzer(analysis: ImageAnalysis(recognizedText: "", labels: ["bottle"])),
            chain: GeneratorChain(generators: [gen]), options: .init(language: language), timeZone: tokyo,
            placeLookup: places)
    }

    func testPhotoUsesShootingDateAndPlace() async throws {
        let d = TempDirectory(); let gen = CapturingGenerator(); let places = StubPlaces("Ebisu")
        let plan = try await snapnamer(gen, places: places).plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil, capturedAt: Date())
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_ebisu_wine-bar.jpg")
        XCTAssertEqual(plan.tags.first, "Ebisu")
        XCTAssertEqual(gen.seen?.isPhoto, true)
        XCTAssertEqual(gen.seen?.place, "Ebisu")
        XCTAssertEqual(places.calls.count, 1)
        XCTAssertEqual(places.calls.first?.0 ?? 0, 35.6467, accuracy: 0.0001)
        XCTAssertEqual(places.calls.first?.2, .english)
    }

    func testBilingualPlaceIsTaggedInBothLanguages() async throws {
        let d = TempDirectory(); let places = StubPlaces("Tsukiji", tags: ["Tsukiji", "築地"])
        let plan = try await snapnamer(CapturingGenerator(), places: places, language: .bilingual)
            .plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_tsukiji_wine-bar.jpg")
        XCTAssertEqual(Array(plan.tags.prefix(2)), ["Tsukiji", "築地"])
    }

    func testPhotoWithoutGPSHasNoPlace() async throws {
        let d = TempDirectory(); let places = StubPlaces("Ebisu")
        let plan = try await snapnamer(CapturingGenerator(), places: places)
            .plan(fileAt: PhotoFixture.jpeg(in: d, gps: nil), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_wine-bar.jpg")
        XCTAssertTrue(places.calls.isEmpty)
    }

    func testFailedLookupStillNames() async throws {
        let d = TempDirectory()
        let plan = try await snapnamer(CapturingGenerator(), places: StubPlaces(nil)).plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_wine-bar.jpg")
    }

    func testPhotoIgnoresFrontmostApp() async throws {
        let d = TempDirectory(); let gen = CapturingGenerator()
        _ = try await snapnamer(gen, places: nil).plan(fileAt: PhotoFixture.jpeg(in: d), appName: "Slack")
        XCTAssertNil(gen.seen?.appName)
    }

    func testNoLookupWhenPlaceIsOff() async throws {
        let d = TempDirectory(); let gen = CapturingGenerator()
        let plan = try await snapnamer(gen, places: nil).plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_wine-bar.jpg")
        XCTAssertNil(gen.seen?.place)
    }

    func testScreenshotIsNotTreatedAsAPhoto() async throws {
        let d = TempDirectory(); let gen = CapturingGenerator()
        let url = d.touch("スクリーンショット 2026-12-08 14.32.10.png")
        _ = try await snapnamer(gen, places: StubPlaces("Ebisu")).plan(fileAt: url, appName: "Slack")
        XCTAssertEqual(gen.seen?.isPhoto, false)
        XCTAssertEqual(gen.seen?.appName, "Slack")
    }
}

final class MapKitPlacePickTests: XCTestCase {
    func testPrefersTheNeighborhoodName() {
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "Ebisu", city: "Shibuya"), "Ebisu")
    }

    /// MapKit names a Japanese spot by its street address, block numbers and all.
    func testTakesTheNeighborhoodFromAStreetAddress() {
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "12, Tsukiji 3-Chōme", city: "Chuo"), "Tsukiji")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "築地3丁目12", city: "中央区"), "築地")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "1-2-3 Ebisu Minami", city: "Shibuya"), "Ebisu Minami")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "恵比寿南１丁目２−３", city: "渋谷区"), "恵比寿南")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "Ginza 4-Chome", city: "Chuo"), "Ginza")
    }

    func testFallsBackToTheCityWhenTheNameIsOnlyNumbers() {
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "1-2-3", city: "Shibuya"), "Shibuya")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: "12, 3-Chōme", city: "Chuo"), "Chuo")
        XCTAssertEqual(MapKitPlaceLookup.pick(name: nil, city: "渋谷区"), "渋谷区")
        XCTAssertNil(MapKitPlaceLookup.pick(name: " ", city: nil))
    }
}

final class PlaceNotRepeatedTests: XCTestCase {
    func testDropsThePlaceFromTheSubject() {
        XCTAssertEqual(NameCheck.dropPlace("wine-glasses-ebisu", place: "Ebisu"), "wine-glasses")
        XCTAssertEqual(NameCheck.dropPlace("shibuya-city-crossing", place: "Shibuya City"), "crossing")
    }

    func testKeepsTheSubjectWhenItIsOnlyThePlace() {
        XCTAssertEqual(NameCheck.dropPlace("ebisu", place: "Ebisu"), "ebisu")
    }

    func testLeavesOtherWordsAlone() {
        XCTAssertEqual(NameCheck.dropPlace("ebisu-beer-museum", place: "Shibuya"), "ebisu-beer-museum")
    }
}

final class PhotoSlugWithoutPlaceTests: XCTestCase {
    func testPhotoNameDoesNotRepeatThePlace() async throws {
        let d = TempDirectory()
        let gen = MockGenerator(name: "m", result: .success(NameSuggestion(slug: "wine-glasses-ebisu")))
        let snapnamer = Snapnamer(
            analyzer: StubAnalyzer(), chain: GeneratorChain(generators: [gen]), options: .init(language: .english),
            timeZone: TimeZone(identifier: "Asia/Tokyo")!, placeLookup: FixedPlace())
        let plan = try await snapnamer.plan(fileAt: PhotoFixture.jpeg(in: d), appName: nil)
        XCTAssertEqual(plan.fileName, "2026-12-09_1929_ebisu_wine-glasses.jpg")
    }
}

private struct FixedPlace: PlaceLookup {
    func place(latitude: Double, longitude: Double, language: NameLanguage) async -> PhotoPlace? { PhotoPlace(name: "Ebisu") }
}
