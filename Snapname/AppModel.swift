import AppKit
import Observation
import os
import SnapnameCore

@MainActor
@Observable
final class AppModel {
    private(set) var folders: [URL] = []
    private(set) var isPaused = false
    private(set) var recent: [RenameRecord] = []
    private(set) var settings: SnapnameSettings
    private(set) var blockedByOtherEdition = false
    /// Called after each rename (Task 9 posts the notification from here).
    @ObservationIgnored var onRenamed: ((RenameRecord) -> Void)?
    /// Called with a short message for results the user should see (failures, bulk results).
    @ObservationIgnored var onMessage: ((String) -> Void)?
    /// True for 2 seconds after a rename when notifications are not allowed.
    private(set) var flashing = false
    @ObservationIgnored private var flashTask: Task<Void, Never>?
    /// Folders (by key) whose "name unprocessed screenshots" run is in progress.
    private(set) var processingFolders: Set<String> = []

    private struct Watch {
        let pipeline: WatchPipeline
        let consumer: Task<Void, Never>
        let accessGranted: Bool
    }

    @ObservationIgnored private let access = FolderAccess()
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let frontmost = FrontmostAppObserver()
    @ObservationIgnored private var watches: [String: Watch] = [:]
    @ObservationIgnored private var running = false
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "snapname", category: "AppModel")

    init() {
        let fm = FileManager.default
        let support = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support"))
            .appendingPathComponent("snapname")
        let settingsURL: URL
        if let groupID = SettingsLocation.appGroupID(infoDictionary: Bundle.main.infoDictionary),
           let container = fm.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            settingsURL = container.appendingPathComponent("settings.json")
        } else {
            settingsURL = support.appendingPathComponent("settings.json")
        }
        store = SettingsStore(fileURL: settingsURL)
        history = HistoryStore(fileURL: support.appendingPathComponent("history.json"))
        settings = store.load()
    }

    /// Starts watching the saved folders. Does nothing when no folder bookmark resolves
    /// (onboarding adds the first one through `addFolder()`) or when the other edition is running.
    func start() {
        guard !running else { return }
        folders = access.resolve()
        if EditionCheck.otherEditionIsRunning() {
            blockedByOtherEdition = true
            return
        }
        blockedByOtherEdition = false
        guard !folders.isEmpty else { return }
        running = true
        for folder in folders { watch(folder) }
        Task { recent = await history.records() }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        for watch in watches.values {
            let pipeline = watch.pipeline
            Task { await pipeline.setPaused(paused) }
        }
    }

    func updateSettings(_ new: SnapnameSettings) {
        settings = new
        do { try store.save(new) } catch {
            Self.log.error("could not save settings: \(error.localizedDescription, privacy: .public)")
        }
        guard running else { return }
        for folder in folders { unwatch(folder) }
        for folder in folders { watch(folder) }
    }

    func addFolder() async {
        guard let url = await access.chooseFolder() else { return }
        guard access.add(url) else { return }
        if running {
            folders.append(url)
            watch(url)
        } else {
            start()
            // Blocked by the other edition: still show the folder.
            folders = access.resolve()
        }
    }

    func removeFolder(_ url: URL) {
        unwatch(url)
        folders.removeAll { FolderAccess.key($0) == FolderAccess.key(url) }
        access.remove(url)
    }

    // MARK: - Menu and notification actions

    func flash() {
        flashTask?.cancel()
        flashing = true
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.flashing = false
        }
    }

    /// Undoes a rename. Failures are reported through `onMessage`.
    func undo(_ id: UUID) async {
        // The store loads its file in init, so this works even before `recent` is filled.
        guard let record = await history.records().first(where: { $0.id == id }) else {
            recent = await history.records()
            onMessage?(Self.message(for: UndoError.renamedFileMissing))
            return
        }
        do {
            _ = try await history.undo(id: id)
            recent = await history.records()
        } catch {
            recent = await history.records()
            // A failure after the file was moved back (e.g. saving the history) is still a success.
            let done = !recent.contains { $0.id == id } && Self.exists(record.originalURL)
            if !done { onMessage?(Self.message(for: error)) }
        }
    }

    /// "Edit name": renames the file to `baseName`. Failures are reported through `onMessage`.
    func rename(_ id: UUID, to baseName: String) async {
        guard let record = await history.records().first(where: { $0.id == id }) else {
            recent = await history.records()
            onMessage?(Self.message(for: UndoError.renamedFileMissing))
            return
        }
        do {
            let url = try await history.rename(id: id, toBaseName: baseName)
            recent = await history.records()
            var updated = recent.first { $0.id == id } ?? record
            updated.renamedURL = url
            updated.warnings = []
            onRenamed?(updated)
        } catch {
            recent = await history.records()
            // The core can throw when saving the history after the file was already renamed.
            if let now = recent.first(where: { $0.id == id }), now.renamedURL != record.renamedURL,
               Self.exists(now.renamedURL) {
                var updated = now
                updated.warnings = []
                onRenamed?(updated)
                return
            }
            onMessage?(Self.message(for: error))
        }
    }

    /// Files in `folder` that would be processed if the user asks (nothing is processed here).
    func unprocessed(in folder: URL) async -> [URL] {
        guard let watch = watches[FolderAccess.key(folder)] else { return [] }
        return await watch.pipeline.unprocessedCaptures()
    }

    /// Processes files the user confirmed. Reports one summary instead of a notification per file.
    func processExisting(_ urls: [URL], in folder: URL) async {
        let key = FolderAccess.key(folder)
        guard let watch = watches[key], !processingFolders.contains(key) else { return }
        processingFolders.insert(key)
        defer { processingFolders.remove(key) }
        var renamed = 0
        var failed = 0
        for await event in await watch.pipeline.processExisting(urls) {
            switch event {
            case .renamed: renamed += 1
            case .failed: failed += 1
            case .skipped: break
            }
        }
        recent = await history.records()
        onMessage?(failed > 0 ? "\(renamed) 件に名前を付けました（\(failed) 件は失敗）" : "\(renamed) 件に名前を付けました")
    }

    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    private static func message(for error: Error) -> String {
        switch error {
        case UndoError.originalNameTaken: "元の名前のファイルが既にあります"
        case UndoError.fileChanged, UndoError.renamedFileMissing: "ファイルが移動または変更されたため戻せません"
        case RenameError.invalidName: "その名前は使えません"
        default: "操作できませんでした"
        }
    }

    // MARK: - Watching

    private func watch(_ folder: URL) {
        let key = FolderAccess.key(folder)
        guard watches[key] == nil else { return }
        let granted = access.beginAccess(folder)
        let pipeline = WatchPipeline(
            folder: folder,
            source: FolderWatcher(folder: folder),
            snapnamer: Snapnamer(chain: .make(settings.provider), options: settings.naming),
            filter: CaptureFilter(includeScreenRecordings: settings.includeScreenRecordings),
            history: history,
            appName: { [frontmost] date in frontmost.name(at: date) }
        )
        let paused = isPaused
        let consumer = Task { [weak self] in
            if paused { await pipeline.setPaused(true) }
            for await event in await pipeline.start() {
                guard let self else { return }
                await self.handle(event)
            }
        }
        watches[key] = Watch(pipeline: pipeline, consumer: consumer, accessGranted: granted)
    }

    private func unwatch(_ folder: URL) {
        guard let watch = watches.removeValue(forKey: FolderAccess.key(folder)) else { return }
        watch.consumer.cancel()
        // Close the scope only after the consumer is done, so an in-flight event is not cut off.
        Task {
            await watch.consumer.value
            if watch.accessGranted { access.endAccess(folder) }
        }
    }

    private func handle(_ event: PipelineEvent) async {
        guard case .renamed(let record) = event else { return }
        recent = await history.records()
        onRenamed?(record)
    }
}
