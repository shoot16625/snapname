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
