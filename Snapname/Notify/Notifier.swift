import AppKit
import Foundation
import SnapnameCore
import UserNotifications

/// Posts the rename notification (with 元に戻す / 名前を編集) and handles its actions.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    private let center = UNUserNotificationCenter.current()

    init(model: AppModel) {
        self.model = model
        super.init()
        center.delegate = self
        let undo = UNNotificationAction(identifier: "undo", title: "元に戻す")
        let edit = UNTextInputNotificationAction(
            identifier: "edit", title: "名前を編集",
            textInputButtonTitle: "変更", textInputPlaceholder: "新しい名前")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "renamed", actions: [undo, edit], intentIdentifiers: []),
        ])
        model.onRenamed = { [weak self] record in self?.notifyRenamed(record) }
        model.onMessage = { [weak self] text in self?.post(text) }
    }

    func notifyRenamed(_ record: RenameRecord) {
        var body = record.renamedURL.lastPathComponent
        for warning in record.warnings { body += "\n" + Self.text(for: warning) }
        post(body, recordID: record.id)
    }

    /// Posts a notification, or flashes the menu bar icon when notifications are not allowed.
    func post(_ body: String, recordID: UUID? = nil) {
        Task {
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else {
                if recordID != nil {
                    model.flash()
                } else {
                    // Not a rename: never show the success icon. The app is menu-bar only, so activate it first.
                    NSApp.activate()
                    let alert = NSAlert()
                    alert.messageText = "snapname"
                    alert.informativeText = body
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "snapname"
            content.body = body
            if let recordID {
                content.categoryIdentifier = "renamed"
                content.userInfo = ["recordID": recordID.uuidString]
            }
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private static func text(for warning: SnapnameWarning) -> String {
        switch warning {
        case .tagsFailed: "タグを付けられませんでした"
        case .keywordsFailed: "Spotlight キーワードを書き込めませんでした"
        case .markFailed: "処理済みのマークを付けられませんでした"
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let idString = response.notification.request.content.userInfo["recordID"] as? String,
              let id = UUID(uuidString: idString) else { return }
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        await handle(action: action, id: id, text: text)
    }

    private func handle(action: String, id: UUID, text: String?) async {
        switch action {
        case "undo": await model.undo(id)
        case "edit":
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { await model.rename(id, to: text) }
        default: break
        }
    }
}
