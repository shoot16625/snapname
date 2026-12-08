import XCTest
@testable import SnapnameCore

final class WriteCompletionTests: XCTestCase {
    func testWaitsUntilSizeIsStable() async throws {
        let d = TempDirectory()
        let url = d.touch("a.png", contents: Data("x".utf8))
        let writer = Task.detached {
            for _ in 0..<3 {
                try await Task.sleep(for: .milliseconds(50))
                let h = try FileHandle(forWritingTo: url)
                try h.seekToEnd(); try h.write(contentsOf: Data("more".utf8)); try h.close()
            }
            return Date()
        }
        // appends every 50ms (< interval), so the size is never stable until the last append
        let stable = await WriteCompletion.waitUntilStable(url, interval: .milliseconds(300), stableChecks: 2, timeout: .seconds(10))
        let returnedAt = Date()
        let sizeAtReturn = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
        let finishedWriting = try await writer.value
        XCTAssertTrue(stable)
        XCTAssertEqual(sizeAtReturn, 1 + 3 * 4)
        XCTAssertGreaterThanOrEqual(returnedAt, finishedWriting)
    }

    func testReturnsTrueForAlreadyStableFile() async {
        let d = TempDirectory()
        let ok = await WriteCompletion.waitUntilStable(d.touch("a.png"), interval: .milliseconds(20), stableChecks: 2, timeout: .seconds(5))
        XCTAssertTrue(ok)
    }

    func testReturnsFalseWhenFileVanishes() async {
        let d = TempDirectory()
        let url = d.touch("a.png")
        let deleter = Task.detached {
            try? await Task.sleep(for: .milliseconds(50))
            try? FileManager.default.removeItem(at: url)
        }
        let ok = await WriteCompletion.waitUntilStable(url, interval: .milliseconds(200), stableChecks: 3, timeout: .seconds(5))
        await deleter.value
        XCTAssertFalse(ok)
    }

    func testReturnsFalseOnTimeout() async {
        let d = TempDirectory()
        let url = d.touch("a.png")
        let growing = Task.detached {
            while !Task.isCancelled {
                if let h = try? FileHandle(forWritingTo: url) {
                    _ = try? h.seekToEnd(); try? h.write(contentsOf: Data("x".utf8)); try? h.close()
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        let ok = await WriteCompletion.waitUntilStable(url, interval: .milliseconds(100), stableChecks: 2, timeout: .milliseconds(500))
        growing.cancel()
        XCTAssertFalse(ok)
    }

    func testEmptyFileIsNotStable() async {
        let d = TempDirectory()
        let ok = await WriteCompletion.waitUntilStable(d.touch("a.png", contents: Data()), interval: .milliseconds(20), stableChecks: 2, timeout: .milliseconds(300))
        XCTAssertFalse(ok)
    }

    func testTimeoutIsLongerForScreenRecordings() {
        XCTAssertEqual(WriteCompletion.timeout(for: URL(fileURLWithPath: "/tmp/a.png")), .seconds(15))
        XCTAssertEqual(WriteCompletion.timeout(for: URL(fileURLWithPath: "/tmp/a.mov")), .seconds(600))
        XCTAssertEqual(WriteCompletion.timeout(for: URL(fileURLWithPath: "/tmp/a.MOV")), .seconds(600))
        XCTAssertEqual(WriteCompletion.timeout(for: URL(fileURLWithPath: "/tmp/a.mp4")), .seconds(600))
    }
}
