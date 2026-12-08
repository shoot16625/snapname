import XCTest
@testable import SnapnameCore

final class EndToEndTests: XCTestCase {
    func testVisionToNameEndToEnd() async throws {
        let d = TempDirectory()
        let src = FixtureImage.png(lines: ["Slack deploy error"], in: d, name: "スクリーンショット 2026-12-08 14.32.10.png")
        let snapnamer = Snapnamer(chain: GeneratorChain(generators: []), options: NameOptions())
        let rec = try await snapnamer.process(fileAt: src, appName: nil)
        let name = rec.renamedURL.lastPathComponent.lowercased()
        XCTAssertTrue(["slack", "deploy", "error"].contains { name.contains($0) }, "unexpected name: \(name)")
        XCTAssertFalse(rec.addedTags.isEmpty)
        XCTAssertTrue(rec.warnings.isEmpty)
    }
}
