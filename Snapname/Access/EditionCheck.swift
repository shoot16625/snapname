import AppKit

enum EditionCheck {
    /// True when the other edition (App Store / direct) of snapname is running.
    static func otherEditionIsRunning(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) -> Bool {
        guard let id = infoDictionary?["SnapnameOtherEditionBundleID"] as? String,
              !id.isEmpty, !id.contains("$(") else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }
}
