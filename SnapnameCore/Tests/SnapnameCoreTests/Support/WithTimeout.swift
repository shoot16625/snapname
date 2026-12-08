import XCTest

/// Runs `operation` and returns its result, or records a test failure and returns nil if it
/// does not finish within `limit`.
func withTimeout<T: Sendable>(
    _ limit: Duration,
    file: StaticString = #filePath, line: UInt = #line,
    _ operation: @escaping @Sendable () async -> T?
) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: limit)
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        if first == nil {
            XCTFail("timed out after \(limit)", file: file, line: line)
        }
        return first
    }
}
