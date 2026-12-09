import XCTest
@testable import SnapnameCore

final class SettingsStoreTests: XCTestCase {
    func testMissingFileLoadsDefaults() {
        let dir = TempDirectory()
        XCTAssertEqual(SettingsStore(fileURL: dir.url.appendingPathComponent("none.json")).load(), SnapnameSettings())
    }

    func testRoundTripCreatesParentFolder() throws {
        let dir = TempDirectory()
        let store = SettingsStore(fileURL: dir.url.appendingPathComponent("a/b/settings.json"))
        var s = SnapnameSettings()
        s.provider.provider = .ollama
        s.naming.language = .english
        s.includeScreenRecordings = true
        try store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    func testBrokenFileLoadsDefaults() {
        let dir = TempDirectory()
        let file = dir.touch("settings.json", contents: Data("not json".utf8))
        XCTAssertEqual(SettingsStore(fileURL: file).load(), SnapnameSettings())
    }

    func testPartlyBrokenFileKeepsGoodParts() {
        let dir = TempDirectory()
        let json = #"{"provider": 42, "naming": {"language":"english","includeTimestamp":true,"timestampFormat":"yyyy","maxLength":40}}"#
        let file = dir.touch("settings.json", contents: Data(json.utf8))
        let s = SettingsStore(fileURL: file).load()
        XCTAssertEqual(s.provider, ProviderSettings())
        XCTAssertEqual(s.naming.language, .english)
        XCTAssertEqual(s.naming.maxLength, 40)
        XCTAssertFalse(s.includeScreenRecordings)
    }

    func testOldSettingsGetPhotoDefaults() {
        let dir = TempDirectory()
        let file = dir.touch("settings.json", contents: Data(#"{"includeScreenRecordings": true}"#.utf8))
        let s = SettingsStore(fileURL: file).load()
        XCTAssertTrue(s.includeScreenRecordings)
        XCTAssertFalse(s.includePhotos)
        XCTAssertTrue(s.includePlace)
    }

    func testPhotoSettingsRoundTrip() throws {
        let dir = TempDirectory()
        let store = SettingsStore(fileURL: dir.url.appendingPathComponent("settings.json"))
        var s = SnapnameSettings()
        s.includePhotos = true
        s.includePlace = false
        try store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    func testSharedFileURL() {
        XCTAssertEqual(
            SettingsLocation.sharedFileURL(home: URL(fileURLWithPath: "/Users/a"), appGroupID: "TEAM123.example.app").path,
            "/Users/a/Library/Group Containers/TEAM123.example.app/settings.json")
    }

    func testAppGroupIDIgnoresUnexpandedOrEmpty() {
        XCTAssertNil(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": "$(SNAPNAME_APP_GROUP_ID)"]))
        XCTAssertNil(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": ""]))
        XCTAssertNil(SettingsLocation.appGroupID(infoDictionary: nil))
        XCTAssertEqual(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": "TEAM123.example.app"]), "TEAM123.example.app")
    }

    func testCLIPrefersEnvironmentThenBundledApp() throws {
        let dir = TempDirectory()
        let fm = FileManager.default
        let macOS = dir.url.appendingPathComponent("Fake.app/Contents/MacOS")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        let plist: [String: Any] = ["SnapnameAppGroupID": "TEAM123.from.plist"]
        try (plist as NSDictionary).write(to: dir.url.appendingPathComponent("Fake.app/Contents/Info.plist"))
        let exe = macOS.appendingPathComponent("snapname")
        try Data("x".utf8).write(to: exe)
        try fm.createDirectory(at: dir.url.appendingPathComponent("bin"), withIntermediateDirectories: true)
        let link = dir.url.appendingPathComponent("bin/snapname")
        try fm.createSymbolicLink(at: link, withDestinationURL: exe)

        XCTAssertEqual(SettingsLocation.appGroupIDForCLI(environment: ["SNAPNAME_APP_GROUP_ID": "TEAM123.from.env"], executableURL: link), "TEAM123.from.env")
        XCTAssertEqual(SettingsLocation.appGroupIDForCLI(environment: ["SNAPNAME_APP_GROUP_ID": ""], executableURL: link), "TEAM123.from.plist")
        XCTAssertEqual(SettingsLocation.appGroupIDForCLI(environment: [:], executableURL: link), "TEAM123.from.plist")
        XCTAssertNil(SettingsLocation.appGroupIDForCLI(environment: [:], executableURL: dir.url.appendingPathComponent("plain/snapname")))
    }
}
