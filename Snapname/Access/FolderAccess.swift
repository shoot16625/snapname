import AppKit
import os

/// Folder choice and security-scoped bookmarks for the sandboxed app.
@MainActor
struct FolderAccess {
    static let defaultsKey = "watchedFolderBookmarks"

    static let screenshotMessage = "スクリーンショットの保存先を変更している場合は、そのフォルダを選択してください"

    /// The Downloads folder, where AirDrop delivers. In the sandbox this is a symlink to the real one;
    /// `key(_:)` resolves it.
    static var downloads: URL? { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first }

    func chooseFolder(
        startingAt directory: FileManager.SearchPathDirectory = .desktopDirectory,
        message: String = Self.screenshotMessage
    ) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: directory, in: .userDomainMask).first
        panel.message = message
        NSApp.activate()
        return await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    /// Resolves the stored bookmarks. Entries that resolve and are fresh keep their stored data untouched.
    /// Stale ones are recreated (inside a security scope). Ones that fail to resolve this launch
    /// (an unmounted drive, say) stay stored. Duplicates are dropped.
    func resolve() -> [URL] {
        var urls: [URL] = []
        var kept: [Data] = []
        var seen: Set<String> = []
        for data in storedBookmarks() {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else {
                Self.log.error("could not resolve a saved folder bookmark; keeping it")
                kept.append(data)
                continue
            }
            guard seen.insert(Self.key(url)).inserted else { continue }
            var entry = data
            if stale {
                let opened = url.startAccessingSecurityScopedResource()
                defer { if opened { url.stopAccessingSecurityScopedResource() } }
                if let fresh = bookmark(for: url) { entry = fresh }
            }
            kept.append(entry)
            urls.append(url)
        }
        if kept != storedBookmarks() { UserDefaults.standard.set(kept, forKey: Self.defaultsKey) }
        return urls
    }

    /// Stores a bookmark for a folder just chosen in the panel. False when it is already stored or cannot be bookmarked.
    @discardableResult
    func add(_ url: URL) -> Bool {
        guard !resolve().contains(where: { Self.key($0) == Self.key(url) }), let data = bookmark(for: url) else { return false }
        UserDefaults.standard.set(storedBookmarks() + [data], forKey: Self.defaultsKey)
        return true
    }

    func remove(_ url: URL) {
        let remaining = storedBookmarks().filter { data in
            var stale = false
            guard let other = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else { return true }
            return Self.key(other) != Self.key(url)
        }
        UserDefaults.standard.set(remaining, forKey: Self.defaultsKey)
    }

    static func key(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "snapname", category: "FolderAccess")

    private func storedBookmarks() -> [Data] {
        UserDefaults.standard.array(forKey: Self.defaultsKey) as? [Data] ?? []
    }

    private func bookmark(for url: URL) -> Data? {
        do { return try url.bookmarkData(options: .withSecurityScope) } catch {
            Self.log.error("could not create a folder bookmark: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Keep this open for as long as the folder is watched.
    @discardableResult
    func beginAccess(_ url: URL) -> Bool { url.startAccessingSecurityScopedResource() }

    func endAccess(_ url: URL) { url.stopAccessingSecurityScopedResource() }
}
