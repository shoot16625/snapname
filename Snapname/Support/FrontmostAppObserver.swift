import AppKit
import SnapnameCore
import Synchronization

/// Records which app came to the front, so a screenshot can be attributed to the app it was taken in.
final class FrontmostAppObserver: @unchecked Sendable {
    private let timeline = Mutex(FrontmostAppTimeline())
    // Set once in init, read in deinit.
    private var token: (any NSObjectProtocol)?

    init() {
        if let name = NSWorkspace.shared.frontmostApplication?.localizedName {
            timeline.withLock { $0.record(name, at: Date()) }
        }
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let name = app?.localizedName, let self else { return }
            self.timeline.withLock { $0.record(name, at: Date()) }
        }
        token = observer
    }

    deinit {
        if let observer = token { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    func name(at date: Date) -> String? {
        timeline.withLock { $0.name(at: date) }
    }
}
