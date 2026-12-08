import FoundationModels
import ServiceManagement
import SnapnameCore
import SwiftUI

/// Wording for the Apple Intelligence availability, shared with onboarding.
enum AppleIntelligenceStatus {
    static var isAvailable: Bool { SystemLanguageModel.default.availability == .available }

    static var text: String {
        switch SystemLanguageModel.default.availability {
        case .available: "使えます"
        case .unavailable(.deviceNotEligible): "この Mac は対応していません"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence がオフです"
        case .unavailable(.modelNotReady): "モデルの準備中です"
        case .unavailable: "今は使えません"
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
        _urlText = State(initialValue: s.provider.ollamaURL.absoluteString)
        _modelText = State(initialValue: s.provider.ollamaModel)
        _formatText = State(initialValue: s.naming.timestampFormat)
    }

    var body: some View {
        Form {
            Section("名前を考える方法") {
                Picker("LLM", selection: $draft.provider.provider) {
                    Text("Apple Intelligence").tag(Provider.apple)
                    Text("Ollama").tag(Provider.ollama)
                    Text("LLM を使わない").tag(Provider.keywords)
                }
                if draft.provider.provider == .apple {
                    LabeledContent("Apple Intelligence", value: AppleIntelligenceStatus.text)
                }
                if draft.provider.provider == .ollama { ollamaFields }
            }
            Section("名前の言語") {
                Picker("言語", selection: $draft.naming.language) {
                    Text("英語だけ").tag(NameLanguage.english)
                    Text("画面の言語").tag(NameLanguage.localized)
                    Text("英語の名前と日本語・英語のタグ").tag(NameLanguage.bilingual)
                }
            }
            Section("名前の形") {
                Toggle("日時を付ける", isOn: $draft.naming.includeTimestamp)
                if draft.naming.includeTimestamp {
                    TextField("日時の形", text: $formatText)
                        .focused($focus, equals: .format)
                        .onSubmit(commitNow)
                    formatSample
                }
                Stepper("最大の文字数: \(draft.naming.maxLength)", value: $draft.naming.maxLength, in: 20...120)
            }
            Section("監視するフォルダ") {
                ForEach(model.folders, id: \.self) { folder in
                    HStack {
                        Text(folder.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("削除") { model.removeFolder(folder) }
                    }
                }
                if model.folders.isEmpty { Text("フォルダが選ばれていません").foregroundStyle(.secondary) }
                Button("追加…") { Task { await model.addFolder() } }
                Text("スクショが保存されるフォルダを選んでください。分からないときは ⌘⇧5 を押して「オプション」→「保存先」で確かめられます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("画面収録も対象にする", isOn: $draft.includeScreenRecordings)
            }
            Section("起動") {
                Toggle("ログイン時に起動", isOn: loginBinding)
                loginHint
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: draft) { scheduleCommit() }
        .onChange(of: focus) { commitNow() }
        .onDisappear { commitNow() }
        .onAppear {
            NSApp.activate()
            loginStatus = SMAppService.mainApp.status
        }
    }

    // MARK: - Ollama

    @ViewBuilder private var ollamaFields: some View {
        TextField("URL", text: $urlText)
            .focused($focus, equals: .url)
            .onSubmit(commitNow)
        if Self.parseURL(urlText) == nil {
            Text("URL の形が正しくありません（例: http://localhost:11434）。いまは \(effectiveURL.host ?? effectiveURL.absoluteString) を使っています")
                .foregroundStyle(.red)
        }
        TextField("モデル名", text: $modelText)
            .focused($focus, equals: .model)
            .onSubmit(commitNow)
        Toggle("画像も渡す", isOn: $draft.provider.ollamaSendImage)
        Stepper("時間切れ: \(Int(draft.provider.timeoutSeconds)) 秒",
                value: $draft.provider.timeoutSeconds, in: 1...120, step: 1)
        if let host = remoteHost {
            Text("画面の内容\(draft.provider.ollamaSendImage ? "（と画像）" : "")が \(host) に送られます")
                .foregroundStyle(.red)
        }
    }

    /// The URL actually in use: the typed one when valid, otherwise the saved one.
    private var effectiveURL: URL { Self.parseURL(urlText) ?? model.settings.provider.ollamaURL }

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
            Text("日時の形が空です。前の形のまま使います").foregroundStyle(.orange)
        } else {
            LabeledContent("見本", value: stamp + "_example-name")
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
        if let url = Self.parseURL(urlText) { s.provider.ollamaURL = url }
        let name = modelText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { s.provider.ollamaModel = name }
        if !formatText.isEmpty { s.naming.timestampFormat = formatText }
        s.provider.timeoutSeconds = min(max(s.provider.timeoutSeconds.rounded(), 1), 120)
        s.naming.maxLength = min(max(s.naming.maxLength, 20), 120)
        guard s != model.settings else { return }
        model.updateSettings(s)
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
        switch loginStatus {
        case .requiresApproval:
            Text("システム設定 > 一般 > ログイン項目 で許可してください").foregroundStyle(.orange)
        case .enabled:
            Text("ログイン時に起動します").foregroundStyle(.secondary)
        default:
            Text("ログイン時には起動しません").foregroundStyle(.secondary)
        }
        if let loginError { Text(loginError).foregroundStyle(.red) }
    }
}
