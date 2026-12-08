import AppKit
import SnapnameCore
import SwiftUI

struct MenuContent: View {
    let model: AppModel

    var body: some View {
        Text(statusText)
        Button(model.isPaused ? "再開" : "一時停止") { model.setPaused(!model.isPaused) }
            .disabled(model.blockedByOtherEdition)
        Divider()
        Menu("最近の名前") {
            if model.recent.isEmpty {
                Text("まだありません")
            }
            ForEach(model.recent) { record in
                Menu("\(record.originalURL.lastPathComponent) → \(record.renamedURL.lastPathComponent)") {
                    Button("元に戻す") { Task { await model.undo(record.id) } }
                        // Undo works only in a folder that is still watched.
                        .disabled(!model.isInWatchedFolder(record.renamedURL))
                    Button("Finder で表示") {
                        NSWorkspace.shared.activateFileViewerSelecting([record.renamedURL])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: record.renamedURL.path))
                }
            }
        }
        ForEach(model.folders, id: \.self) { folder in
            Button(model.folders.count > 1
                   ? "「\(folder.lastPathComponent)」の未処理のスクショに名前を付ける…"
                   : "このフォルダの未処理のスクショに名前を付ける…") {
                Task { await confirmAndProcess(folder) }
            }
            .disabled(model.blockedByOtherEdition || model.processingFolders.contains(FolderAccess.key(folder)))
        }
        Divider()
        SettingsLink { Text("設定…") }
        Button("終了") { NSApplication.shared.terminate(nil) }
    }

    private var statusText: String {
        if model.blockedByOtherEdition { return "もう一方の snapname が動いています" }
        if model.isPaused { return "一時停止中" }
        if model.folders.isEmpty { return "フォルダが選ばれていません" }
        return "監視中: " + model.folders.map(\.lastPathComponent).joined(separator: "、")
    }

    private func confirmAndProcess(_ folder: URL) async {
        let urls = await model.unprocessed(in: folder)
        NSApp.activate()
        let alert = NSAlert()
        if urls.isEmpty {
            alert.messageText = "未処理のスクショはありません"
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }
        alert.messageText = "\(urls.count) 件のスクショに名前を付けますか？"
        alert.informativeText = "「\(folder.lastPathComponent)」にある、まだ名前を付けていないスクリーンショットです。"
        alert.addButton(withTitle: "名前を付ける")
        alert.addButton(withTitle: "キャンセル")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        await model.processExisting(urls, in: folder)
    }
}
