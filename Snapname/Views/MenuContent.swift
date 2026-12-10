import AppKit
import QuickLookThumbnailing
import SnapnameCore
import SwiftUI

/// The panel shown from the menu bar icon: what snapname is doing, the names it gave recently
/// (with undo, edit and reveal right on each row), and the watched folders.
struct MenuContent: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(model: model)
            Divider()
            RecentSection(model: model)
            if !model.folders.isEmpty {
                Divider()
                FolderSection(model: model)
            }
            if let update = model.availableUpdate {
                Divider()
                UpdateRow(update: update)
            }
            Divider()
            Footer(version: model.appVersion)
        }
        .frame(width: 360)
    }
}

// MARK: - Header

private struct StatusHeader: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            AppIconImage(size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("snapname").font(.headline)
                HStack(spacing: 5) {
                    Circle().fill(state.color).frame(width: 7, height: 7)
                    Text(state.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            Toggle("監視", isOn: Binding(get: { !model.isPaused }, set: { model.setPaused(!$0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(model.blockedByOtherEdition || model.folders.isEmpty)
                .help(model.isPaused ? "監視を再開" : "監視を一時停止")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var state: (text: String, color: Color) {
        if model.blockedByOtherEdition { return ("別の snapname が起動しています", .red) }
        if model.folders.isEmpty { return ("フォルダが設定されていません", .red) }
        if model.isPaused { return ("一時停止中", .orange) }
        return ("監視中 · " + model.folders.map(\.lastPathComponent).joined(separator: "、"), .green)
    }
}

// MARK: - Recent names

private struct RecentSection: View {
    let model: AppModel
    private static let visibleRows = 5
    private static let rowHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("履歴")
            if model.recent.isEmpty {
                EmptyRecent()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.recent) { record in
                            RecentRow(model: model, record: record)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .frame(height: Self.rowHeight * CGFloat(min(model.recent.count, Self.visibleRows)) + 4)
                .scrollIndicators(.automatic)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct EmptyRecent: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text("スクリーンショットを撮ると、ここに履歴が表示されます")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("⌘⇧4 で撮ってみてください")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

private struct RecentRow: View {
    let model: AppModel
    let record: RenameRecord
    @State private var hovering = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    private var fileExists: Bool { FileManager.default.fileExists(atPath: record.renamedURL.path) }
    private var canChange: Bool { fileExists && model.isInWatchedFolder(record.renamedURL) }
    private var newName: String { record.renamedURL.deletingPathExtension().lastPathComponent }

    var body: some View {
        HStack(spacing: 10) {
            Thumbnail(url: record.renamedURL)
            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("新しい名前", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)
                        .focused($fieldFocused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                } else {
                    Text(newName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(record.renamedURL.lastPathComponent)
                }
                HStack(spacing: 4) {
                    Text(record.date, format: .relative(presentation: .named))
                    Text("·")
                    Text("変更前: " + record.originalURL.deletingPathExtension().lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if editing {
                RowButton("checkmark", help: "確定", action: commit)
                RowButton("xmark", help: "キャンセル") { editing = false }
            } else if hovering {
                RowButton("pencil", help: "名前を編集", action: startEditing).disabled(!canChange)
                RowButton("arrow.uturn.backward", help: "元の名前に戻す") {
                    Task { await model.undo(record.id) }
                }
                .disabled(!canChange)
                RowButton("magnifyingglass", help: "Finder で表示") {
                    NSWorkspace.shared.activateFileViewerSelecting([record.renamedURL])
                }
                .disabled(!fileExists)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(hovering || editing ? Color.primary.opacity(0.07) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { if fileExists { NSWorkspace.shared.open(record.renamedURL) } }
        .opacity(fileExists ? 1 : 0.5)
    }

    private func startEditing() {
        draft = newName
        editing = true
        fieldFocused = true
    }

    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        editing = false
        guard !text.isEmpty, text != newName else { return }
        Task { await model.rename(record.id, to: text) }
    }
}

private struct RowButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    init(_ systemImage: String, help: String, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// A Quick Look thumbnail of the file, with a placeholder while it loads or when the file is gone.
private struct Thumbnail: View {
    let url: URL
    @State private var image: NSImage?
    private static let size = CGSize(width: 48, height: 36)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: ScreenCaptureDetector.isMovie(url) ? "video" : "photo")
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.1)))
        .task(id: url) { image = await Self.load(url) }
    }

    private static func load(_ url: URL) async -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: size, scale: scale, representationTypes: .thumbnail)
        guard let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        return thumbnail.nsImage
    }
}

// MARK: - Folders

private struct FolderSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("フォルダ")
            ForEach(model.folders, id: \.self) { folder in
                FolderRow(model: model, folder: folder)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct FolderRow: View {
    let model: AppModel
    let folder: URL

    private var processing: Bool { model.processingFolders.contains(FolderAccess.key(folder)) }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                .resizable()
                .frame(width: 20, height: 20)
            Text(folder.lastPathComponent)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folder.path)
            Spacer(minLength: 8)
            if processing {
                ProgressView().controlSize(.small)
                Text("処理中…").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("未処理のファイルに名前を付ける…") { Task { await confirmAndProcess() } }
                    .controlSize(.small)
                    .disabled(model.blockedByOtherEdition)
                    .help("このフォルダにある、まだ名前を付けていないスクリーンショットに名前を付けます")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
    }

    private func confirmAndProcess() async {
        let urls = await model.unprocessed(in: folder)
        NSApp.activate()
        let alert = NSAlert()
        if urls.isEmpty {
            alert.messageText = "未処理のスクリーンショットはありません"
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }
        alert.messageText = "\(urls.count) 件のスクリーンショットに名前を付けますか？"
        alert.informativeText = "「\(folder.lastPathComponent)」にある、まだ名前を付けていないスクリーンショットです。"
        alert.addButton(withTitle: "名前を付ける")
        alert.addButton(withTitle: "キャンセル")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        await model.processExisting(urls, in: folder)
    }
}

// MARK: - Update

private struct UpdateRow: View {
    let update: AvailableUpdate

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
            Text("v\(update.version) が出ました").font(.callout).lineLimit(1)
            Spacer(minLength: 8)
            UpdateActionsMenu(update: update)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
    }
}

// MARK: - Footer

private struct Footer: View {
    let version: String
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack {
            Button {
                // A menu bar app is never active on its own: without this the window opens behind others.
                NSApp.activate()
                openSettings()
            } label: {
                Label("設定…", systemImage: "gearshape")
            }
            .keyboardShortcut(",")
            Spacer()
            Text("v\(version)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .help("snapname のバージョン")
            Spacer()
            Button("終了") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
    }
}

/// The app's own icon. The image has the standard transparent margin around its rounded square.
struct AppIconImage: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
