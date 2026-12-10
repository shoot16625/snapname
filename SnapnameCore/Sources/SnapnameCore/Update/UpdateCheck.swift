import Foundation

/// A newer release found on GitHub.
public struct AvailableUpdate: Equatable, Sendable {
    public let version: String
    public let pageURL: URL
}

/// Asks GitHub for the latest release and tells whether it is newer than the running version.
/// It only reports: installing stays with the user (Homebrew or the install script).
public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/shoot16625/snapname/releases/latest")!

    /// The latest release when it is newer than `currentVersion`, nil when it is not or the check fails.
    public static func newerRelease(than currentVersion: String, session: URLSession = .shared) async -> AvailableUpdate? {
        var request = URLRequest(url: latestReleaseURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return newerRelease(than: currentVersion, json: data)
    }

    static func newerRelease(than currentVersion: String, json: Data) -> AvailableUpdate? {
        struct Release: Decodable {
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: json),
              release.draft != true, release.prerelease != true,
              isNewer(release.tag_name, than: currentVersion) else { return nil }
        return AvailableUpdate(version: numbers(release.tag_name).map(String.init).joined(separator: "."),
                               pageURL: release.html_url)
    }

    /// Compares dotted versions ("v0.10.0" > "0.9.1"); a leading "v" is ignored, missing parts count as 0.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = numbers(candidate), b = numbers(current)
        guard !a.isEmpty, !b.isEmpty else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        var s = Substring(version.trimmingCharacters(in: .whitespaces))
        if s.first == "v" || s.first == "V" { s = s.dropFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? [] : parts.compactMap { $0 }
    }
}
