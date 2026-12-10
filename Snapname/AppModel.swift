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
    /// A newer release on GitHub (direct edition only; the App Store updates its own edition).
    private(set) var availableUpdate: AvailableUpdate?
    /// How the last update check went, for the settings window.
    private(set) var updateCheckState: UpdateCheckState = .notChecked
    /// The running version (CFBundleShortVersionString).
    let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// The direct edition checks GitHub for updates; the App Store updates its own edition.
    let isDirectEdition = Bundle.main.bundleIdentifier == "party.yoriai.snapname.direct"
    /// Called once per new version found, to tell the user.
    @ObservationIgnored var onUpdateFound: ((AvailableUpdate) -> Void)?
    @ObservationIgnored private var updateTask: Task<Void, Never>?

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
    /// When a live-rename failure was last shown, so a burst of failures shows one message.
    @ObservationIgnored private var lastFailureMessage: Date?
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "snapname", category: "AppModel")
    private static let pipelineLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "snapname", category: "pipeline")

    init() {
        let fm = FileManager.default
        let support = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support"))
            .appendingPathComponent("snapname")
        var settingsURL = support.appendingPathComponent("settings.json")
        if let groupID = SettingsLocation.appGroupID(infoDictionary: Bundle.main.infoDictionary) {
            // Without the application-groups entitlement (added in Plan 3) the sandbox cannot write the
            // group container; settings would silently reset, so use Application Support instead.
            if let container = fm.containerURL(forSecurityApplicationGroupIdentifier: groupID),
               Self.isWritableDirectory(container) {
                settingsURL = container.appendingPathComponent("settings.json")
            } else {
                Self.log.error("app group container is not writable; using Application Support for settings")
            }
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

    /// Checks GitHub for a newer release now and then once a day. Only the direct edition checks.
    func startUpdateChecks() {
        guard updateTask == nil, isDirectEdition else { return }
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkForUpdates()
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    /// Asks GitHub for the latest release now. Notifies once per new version found.
    func checkForUpdates() async {
        guard isDirectEdition, updateCheckState != .checking else { return }
        updateCheckState = .checking
        switch await UpdateCheck.check(currentVersion: appVersion) {
        case .available(let update):
            availableUpdate = update
            updateCheckState = .checked(Date())
            let defaults = UserDefaults.standard
            if defaults.string(forKey: "notifiedUpdateVersion") != update.version {
                defaults.set(update.version, forKey: "notifiedUpdateVersion")
                onUpdateFound?(update)
            }
        case .upToDate:
            availableUpdate = nil
            updateCheckState = .checked(Date())
        case .failed:
            // Keep an update found earlier: a failed check says nothing about it.
            updateCheckState = .failed
        }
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
        // Update in place: rebuilding would drop queued files and hide them in a new snapshot.
        for watch in watches.values {
            let pipeline = watch.pipeline
            let snapnamer = Self.snapnamer(for: new)
            let filter = CaptureFilter(includeScreenRecordings: new.includeScreenRecordings, includePhotos: new.includePhotos)
            Task { await pipeline.update(snapnamer: snapnamer, filter: filter) }
        }
    }

    /// True when `url` is directly in a folder that is being watched (undo and edit work only there).
    func isInWatchedFolder(_ url: URL) -> Bool {
        let parent = FolderAccess.key(url.deletingLastPathComponent())
        return folders.contains { FolderAccess.key($0) == parent }
    }

    /// True when the Downloads folder, where AirDrop delivers photos, is watched.
    var watchesDownloads: Bool {
        guard let downloads = FolderAccess.downloads else { return true }
        return folders.contains { FolderAccess.key($0) == FolderAccess.key(downloads) }
    }

    func addFolder() async {
        await add(access.chooseFolder())
    }

    /// Opens the panel at Downloads, so the user can grant the sandbox access to it with one click.
    func addDownloadsFolder() async {
        await add(access.chooseFolder(
            startingAt: .downloadsDirectory,
            message: "AirDrop の写真は「ダウンロード」に届きます。このまま「開く」を押してください"))
    }

    private func add(_ chosen: URL?) async {
        guard let url = chosen else { return }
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
        guard isInWatchedFolder(record.renamedURL) else { onMessage?(Self.notWatchedMessage); return }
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
        guard isInWatchedFolder(record.renamedURL) else { onMessage?(Self.notWatchedMessage); return }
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
            case .failed(let url, let reason):
                failed += 1
                Self.pipelineLog.error("could not rename \(url.lastPathComponent, privacy: .private): \(reason, privacy: .public)")
            case .skipped(let url, let reason):
                Self.pipelineLog.debug("skipped \(url.lastPathComponent, privacy: .private): \(reason.rawValue, privacy: .public)")
            }
        }
        recent = await history.records()
        onMessage?(failed > 0 ? "\(renamed) 件に名前を付けました（\(failed) 件は失敗）" : "\(renamed) 件に名前を付けました")
    }

    private static let notWatchedMessage = "このフォルダは監視対象から外れているため、元に戻せません"

    private static func isWritableDirectory(_ url: URL) -> Bool {
        let fm = FileManager.default
        do { try fm.createDirectory(at: url, withIntermediateDirectories: true) } catch { return false }
        return fm.isWritableFile(atPath: url.path)
    }

    private static func snapnamer(for settings: SnapnameSettings) -> Snapnamer {
        Snapnamer(
            chain: .make(settings.provider, language: settings.naming.language), options: settings.naming,
            placeLookup: settings.includePhotos && settings.includePlace ? MapKitPlaceLookup() : nil)
    }

    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    private static func message(for error: Error) -> String {
        switch error {
        case UndoError.originalNameTaken: "元の名前のファイルがすでにあるため、元に戻せません"
        case UndoError.fileChanged, UndoError.renamedFileMissing: "ファイルが移動または変更されたため、元に戻せません"
        case RenameError.invalidName: "この名前は使用できません"
        default: "処理に失敗しました"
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
            snapnamer: Self.snapnamer(for: settings),
            filter: CaptureFilter(
                includeScreenRecordings: settings.includeScreenRecordings, includePhotos: settings.includePhotos),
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
        switch event {
        case .renamed(let record):
            recent = await history.records()
            onRenamed?(record)
        case .skipped(let url, let reason):
            Self.pipelineLog.debug("skipped \(url.lastPathComponent, privacy: .private): \(reason.rawValue, privacy: .public)")
        case .failed(let url, let reason):
            Self.pipelineLog.error("could not rename \(url.lastPathComponent, privacy: .private): \(reason, privacy: .public)")
            // At most one message per 10 seconds; the rest are only logged.
            let now = Date()
            if let last = lastFailureMessage, now.timeIntervalSince(last) < 10 { return }
            lastFailureMessage = now
            onMessage?("\(url.lastPathComponent) の名前を変更できませんでした")
        }
    }
}

enum UpdateCheckState: Equatable {
    case notChecked
    case checking
    case checked(Date)
    case failed
}
