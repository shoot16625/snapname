import FoundationModels
import ServiceManagement
import SnapnameCore
import SwiftUI

/// Wording for the Apple Intelligence availability, shared with onboarding.
enum AppleIntelligenceStatus {
    static var isAvailable: Bool { SystemLanguageModel.default.availability == .available }

    static var text: String {
        switch SystemLanguageModel.default.availability {
        case .available: "利用可能"
        case .unavailable(.deviceNotEligible): "この Mac は対応していません"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence がオフです"
        case .unavailable(.modelNotReady): "モデルを準備中です"
        case .unavailable: "現在は利用できません"
        }
    }
}

struct SettingsView: View {
    let model: AppModel

    @State private var draft: SnapnameSettings
    @State private var urlText: String
    @State private var modelText: String
    @State private var formatText: String
    @State private var commitTask: Task<Void, Never>?
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @FocusState private var focus: Field?

    private enum Field { case url, model, format }

    init(model: AppModel) {
        self.model = model
        let s = model.settings
        _draft = State(initialValue: s)
        let server = s.provider.server(for: s.provider.provider)
        _urlText = State(initialValue: server.url.absoluteString)
        _modelText = State(initialValue: server.model)
        _formatText = State(initialValue: s.naming.timestampFormat)
    }

    var body: some View {
        Form {
            Section("命名方法") {
                Picker("使用する AI", selection: $draft.provider.provider) {
                    Text("Apple Intelligence").tag(Provider.apple)
                    Text("Ollama").tag(Provider.ollama)
                    Text("LM Studio").tag(Provider.lmstudio)
                    Text("使用しない（キーワードのみ）").tag(Provider.keywords)
                }
                if draft.provider.provider == .apple {
                    LabeledContent("Apple Intelligence", value: AppleIntelligenceStatus.text)
                }
                if draft.provider.provider.usesServer { serverFields }
            }
            Section("ファイル名の言語") {
                Picker("言語", selection: $draft.naming.language) {
                    Text("英語のみ").tag(NameLanguage.english)
                    Text("画面に写っている言語").tag(NameLanguage.localized)
                    Text("英語（タグは日本語と英語）").tag(NameLanguage.bilingual)
                }
            }
            Section("ファイル名の形式") {
                Toggle("日時を含める", isOn: $draft.naming.includeTimestamp)
                if draft.naming.includeTimestamp {
                    TextField("日時の書式", text: $formatText)
                        .focused($focus, equals: .format)
                        .onSubmit(commitNow)
                    formatSample
                }
                Stepper("最大文字数: \(draft.naming.maxLength)", value: $draft.naming.maxLength, in: 20...120)
            }
            Section("監視するフォルダ") {
                ForEach(model.folders, id: \.self) { folder in
                    HStack {
                        Text(folder.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("削除") { model.removeFolder(folder) }
                    }
                }
                if model.folders.isEmpty { Text("フォルダが設定されていません").foregroundStyle(.secondary) }
                HStack {
                    Button("追加…") { Task { await model.addFolder() } }
                    InfoButton("スクリーンショットの保存先フォルダを選択してください。保存先は ⌘⇧5 の「オプション」→「保存先」で確認できます。")
                }
                Toggle("画面収録も対象にする", isOn: $draft.includeScreenRecordings)
                Toggle(isOn: $draft.includePhotos) {
                    HStack {
                        Text("カメラの写真も対象にする")
                        InfoButton("iPhone から AirDrop した写真などに、写っている内容から名前を付けます。AirDrop の写真は「ダウンロード」フォルダに届きます。")
                    }
                }
                if draft.includePhotos, !model.watchesDownloads {
                    HStack(alignment: .firstTextBaseline) {
                        Label("「ダウンロード」を監視していないため、AirDrop の写真には名前が付きません。", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("ダウンロードを追加…") { Task { await model.addDownloadsFolder() } }
                    }
                    .padding(.leading, 20)
                }
                if draft.includePhotos {
                    Toggle(isOn: $draft.includePlace) {
                        HStack {
                            Text("撮影場所を名前に入れる")
                            InfoButton("写真の位置情報を Apple の地図サービスに送って、地名を調べます。")
                        }
                    }
                    .padding(.leading, 20)
                }
            }
            Section("起動") {
                Toggle("ログイン時に起動", isOn: loginBinding)
                loginHint
            }
            VersionSection(model: model)
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: draft.provider.provider) { old, new in
            // Keep what was typed for the server being left, then show the chosen one's values.
            storeServerFields(into: &draft, for: old)
            let server = draft.provider.server(for: new)
            urlText = server.url.absoluteString
            modelText = server.model
        }
        .onChange(of: draft) { scheduleCommit() }
        .onChange(of: focus) { commitNow() }
        .onDisappear { commitNow() }
        .onAppear {
            NSApp.activate()
            loginStatus = SMAppService.mainApp.status
        }
    }

    // MARK: - Local LLM server (Ollama or LM Studio)

    @ViewBuilder private var serverFields: some View {
        TextField("URL", text: $urlText)
            .focused($focus, equals: .url)
            .onSubmit(commitNow)
        if Self.parseURL(urlText) == nil {
            Text("URL の形式が正しくありません（例: \(ProviderSettings().server(for: draft.provider.provider).url.absoluteString)）。現在は \(effectiveURL.host ?? effectiveURL.absoluteString) を使用しています")
                .foregroundStyle(.red)
        }
        TextField("モデル名", text: $modelText)
            .focused($focus, equals: .model)
            .onSubmit(commitNow)
        Toggle("画像も送信する", isOn: $draft.provider.ollamaSendImage)
        Stepper("タイムアウト: \(Int(draft.provider.timeoutSeconds)) 秒",
                value: $draft.provider.timeoutSeconds, in: 1...120, step: 1)
        if let host = remoteHost {
            Text("画面の文字\(draft.provider.ollamaSendImage ? "と画像" : "")を \(host) に送信します")
                .foregroundStyle(.red)
        }
    }

    /// The URL actually in use: the typed one when valid, otherwise the saved one.
    private var effectiveURL: URL {
        Self.parseURL(urlText) ?? model.settings.provider.server(for: draft.provider.provider).url
    }

    private var remoteHost: String? {
        let url = effectiveURL
        return OllamaGenerator(baseURL: url, model: modelText).isRemote ? (url.host ?? url.absoluteString) : nil
    }

    private static func parseURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else { return nil }
        return url
    }

    // MARK: - Date format sample

    @ViewBuilder private var formatSample: some View {
        let stamp = formatText.isEmpty ? "" : NameFormatter.timestamp(format: formatText, at: Date())
        if stamp.isEmpty {
            Text("日時の書式が空のため、以前の書式を使用します").foregroundStyle(.orange)
        } else {
            LabeledContent("プレビュー", value: stamp + "_example-name")
        }
    }

    // MARK: - Saving

    private func scheduleCommit() {
        commitTask?.cancel()
        commitTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            commitNow()
        }
    }

    private func commitNow() {
        commitTask?.cancel()
        var s = draft
        storeServerFields(into: &s, for: s.provider.provider)
        if !formatText.isEmpty { s.naming.timestampFormat = formatText }
        s.provider.timeoutSeconds = min(max(s.provider.timeoutSeconds.rounded(), 1), 120)
        s.naming.maxLength = min(max(s.naming.maxLength, 20), 120)
        guard s != model.settings else { return }
        model.updateSettings(s)
    }

    /// Writes the typed URL and model into `provider`'s fields. Text that isn't usable is left out.
    private func storeServerFields(into s: inout SnapnameSettings, for provider: Provider) {
        guard provider.usesServer else { return }
        let current = s.provider.server(for: provider)
        let name = modelText.trimmingCharacters(in: .whitespacesAndNewlines)
        s.provider.setServer(url: Self.parseURL(urlText) ?? current.url, model: name.isEmpty ? current.model : name, for: provider)
    }

    // MARK: - Login item

    private var loginBinding: Binding<Bool> {
        Binding(
            get: { loginStatus == .enabled || loginStatus == .requiresApproval },
            set: { on in
                loginError = nil
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    loginError = error.localizedDescription
                }
                loginStatus = SMAppService.mainApp.status
            })
    }

    @ViewBuilder private var loginHint: some View {
        if loginStatus == .requiresApproval {
            Text("システム設定 > 一般 > ログイン項目 で許可してください").foregroundStyle(.orange)
        }
        if let loginError { Text(loginError).foregroundStyle(.red) }
    }
}

private extension Provider {
    var usesServer: Bool { self == .ollama || self == .lmstudio }
}

private extension ProviderSettings {
    /// The URL and model of a local server. Apple Intelligence and keywords have none, so Ollama's is given.
    func server(for provider: Provider) -> (url: URL, model: String) {
        provider == .lmstudio ? (lmStudioURL, lmStudioModel) : (ollamaURL, ollamaModel)
    }

    mutating func setServer(url: URL, model: String, for provider: Provider) {
        switch provider {
        case .ollama: ollamaURL = url; ollamaModel = model
        case .lmstudio: lmStudioURL = url; lmStudioModel = model
        case .apple, .keywords: break
        }
    }
}

/// An ⓘ next to a setting: clicking it shows the explanation. Tooltips do not show reliably in a menu-bar app's window.
private struct InfoButton: View {
    let text: String
    @State private var shown = false

    init(_ text: String) { self.text = text }

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("説明")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
    }
}
