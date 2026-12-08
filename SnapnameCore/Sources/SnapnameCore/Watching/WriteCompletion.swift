import Foundation

public enum WriteCompletion {
    /// How long to wait for a file to finish being written. Screen recordings are written in place
    /// for as long as the recording runs, so they get much longer than screenshots.
    public static func timeout(for url: URL) -> Duration {
        ["mov", "mp4"].contains(url.pathExtension.lowercased()) ? .seconds(600) : .seconds(15)
    }

    /// `stableChecks` は同じ大きさを続けて見た回数（2 なら、1 interval のあいだ変わらなかった）。
    /// ファイルの大きさを `interval` ごとに見て、0 より大きい同じ値が `stableChecks` 回続いたら true。
    /// ファイルが消えた・`timeout` を過ぎた・キャンセルされたときは false。
    public static func waitUntilStable(
        _ url: URL,
        interval: Duration = .milliseconds(300),
        stableChecks: Int = 2,
        timeout: Duration = .seconds(15)
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var last: UInt64?
        var matches = 0
        while true {
            guard let size = size(of: url) else { return false }
            if size > 0, size == last { matches += 1 } else { matches = size > 0 ? 1 : 0 }
            last = size
            if matches >= max(stableChecks, 1) { return true }
            if clock.now >= deadline { return false }
            do { try await Task.sleep(for: interval) } catch { return false }
        }
    }

    private static func size(of url: URL) -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let n = attrs[.size] as? NSNumber else { return nil }
        return n.uint64Value
    }
}
