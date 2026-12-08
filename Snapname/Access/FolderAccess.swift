import AppKit

/// Folder choice and security-scoped bookmarks for the sandboxed app.
@MainActor
struct FolderAccess {
    static let defaultsKey = "watchedFolderBookmarks"

    func chooseFolder() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.message = "スクショの保存先を変えている人は、そのフォルダを選んでください"
        NSApp.activate()
        return await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    func save(_ urls: [URL]) {
        let bookmarks = urls.compactMap { try? $0.bookmarkData(options: .withSecurityScope) }
        UserDefaults.standard.set(bookmarks, forKey: Self.defaultsKey)
    }

    /// Stale bookmarks are recreated; ones that cannot be resolved are dropped.
    func resolve() -> [URL] {
        let stored = UserDefaults.standard.array(forKey: Self.defaultsKey) as? [Data] ?? []
        var urls: [URL] = []
        var changed = false
        for data in stored {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else {
                changed = true
                continue
            }
            if stale { changed = true }
            urls.append(url)
        }
        if changed { save(urls) }
        return urls
    }

    /// Keep this open for as long as the folder is watched.
    @discardableResult
    func beginAccess(_ url: URL) -> Bool { url.startAccessingSecurityScopedResource() }

    func endAccess(_ url: URL) { url.stopAccessingSecurityScopedResource() }
}
