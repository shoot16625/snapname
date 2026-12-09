import ServiceManagement
import SwiftUI
import UserNotifications

struct OnboardingView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("onboardingDone") private var onboardingDone = false

    @State private var notificationResult: String?
    @State private var loginOn = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var loginStatus = SMAppService.mainApp.status

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                AppIconImage(size: 64)
                Text("snapname へようこそ").font(.title.bold())
            }

            step("1. スクリーンショットの保存先を選択（必須）") {
                Text("スクリーンショットの保存先フォルダを選択してください。保存先は ⌘⇧5 の「オプション」→「保存先」で確認できます。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(model.folders, id: \.self) { Text($0.path).lineLimit(1).truncationMode(.middle) }
                Button("フォルダを選択…") { Task { await model.addFolder() } }
            }
            step("2. 通知を許可") {
                Text("名前を付けたときに通知します。許可しなくても利用できます。").foregroundStyle(.secondary)
                HStack {
                    Button("通知を許可…") {
                        Task {
                            let granted = try? await UNUserNotificationCenter.current()
                                .requestAuthorization(options: [.alert, .sound])
                            notificationResult = granted == true ? "許可されました" : "許可されませんでした"
                        }
                    }
                    if let notificationResult { Text(notificationResult).foregroundStyle(.secondary) }
                }
            }
            step("3. ログイン時に起動") {
                Toggle("ログイン時に自動で起動する", isOn: Binding(
                    get: { loginOn },
                    set: { on in
                        loginError = nil
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch { loginError = error.localizedDescription }
                        loginStatus = SMAppService.mainApp.status
                        loginOn = loginStatus == .enabled || loginStatus == .requiresApproval
                    }))
                if loginStatus == .requiresApproval {
                    Text("システム設定 > 一般 > ログイン項目 で許可してください").foregroundStyle(.orange)
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            step("4. Apple Intelligence") {
                Text("Apple Intelligence: \(AppleIntelligenceStatus.text)")
                if !AppleIntelligenceStatus.isAvailable {
                    Text("設定で Ollama や LM Studio を選択できます").foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button("始める") {
                    onboardingDone = true
                    model.start()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.folders.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear { NSApp.activate() }
    }

    private func step<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content()
        }
    }
}
