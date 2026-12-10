import AppKit
import SnapnameCore
import SwiftUI

/// The ways to get a newer release. The app is sandboxed and cannot replace itself, so it hands
/// the user the command to paste into Terminal, or the release page.
struct UpdateActionsMenu: View {
    let update: AvailableUpdate
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Menu(copied ? "コピーしました" : "アップデート…") {
            Button("Homebrew のコマンドをコピー") { copy(UpdateCheck.homebrewCommand) }
            Button("インストールスクリプトのコマンドをコピー") { copy(UpdateCheck.installScriptCommand) }
            Divider()
            Button("ターミナルを開く") { openTerminal() }
            Button("リリースページを開く") { NSWorkspace.shared.open(update.pageURL) }
        }
        .fixedSize()
        .help("コピーしたコマンドをターミナルに貼り付けて実行すると \(update.version) に更新されます")
    }

    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    private func openTerminal() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// The settings section with the running version and, in the direct edition, the update check.
struct VersionSection: View {
    let model: AppModel

    var body: some View {
        Section("バージョン") {
            LabeledContent("snapname", value: model.appVersion)
            if model.isDirectEdition {
                if let update = model.availableUpdate {
                    LabeledContent {
                        UpdateActionsMenu(update: update)
                    } label: {
                        Label("v\(update.version) が出ました", systemImage: "arrow.down.circle.fill")
                    }
                    Text("コピーしたコマンドをターミナルに貼り付けて実行してください。Homebrew で入れた場合は Homebrew のコマンドを使います。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LabeledContent {
                    Button("今すぐ確認") { Task { await model.checkForUpdates() } }
                        .disabled(model.updateCheckState == .checking)
                } label: {
                    status
                }
            } else {
                Text("App Store から更新されます").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch model.updateCheckState {
        case .notChecked:
            Text("まだ確認していません").foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("確認中…").foregroundStyle(.secondary)
            }
        case .checked(let date):
            HStack(spacing: 4) {
                Text(model.availableUpdate == nil ? "最新です ·" : "最終確認:")
                Text(date, format: .relative(presentation: .named))
            }
            .foregroundStyle(.secondary)
        case .failed:
            Text("確認できませんでした（ネットワークを確認してください）").foregroundStyle(.orange)
        }
    }
}
