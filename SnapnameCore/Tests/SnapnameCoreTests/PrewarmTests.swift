import XCTest
@testable import SnapnameCore

final class PrewarmTests: XCTestCase {
    func testPrewarmDoesNotCrash() {
        FoundationModelsGenerator.prewarm()
    }
}
