import SwiftUI

@main
struct SnapnameApp: App {
    @State private var model: AppModel
    @State private var notifier: Notifier

    init() {
        Warmup.run()
        let model = AppModel()
        _notifier = State(initialValue: Notifier(model: model))
        model.start()
        model.startUpdateChecks()
        _model = State(initialValue: model)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.flashing ? "checkmark.circle" : "text.viewfinder")
                .modifier(OnboardingLauncher())
        }
        .menuBarExtraStyle(.window)
        Window("snapname", id: "onboarding") {
            OnboardingView(model: model)
        }
        .windowResizability(.contentSize)
        // SwiftUI would open this window at every launch (and restore it after a quit), behind other
        // apps since a menu bar app is never active; it then surfaced when the settings window closed.
        // OnboardingLauncher opens it only while onboarding is unfinished.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowLevel(.floating)
        Settings {
            SettingsView(model: model)
        }
    }
}

/// Opens the onboarding window once at launch when it has not been completed.
private struct OnboardingLauncher: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("onboardingDone") private var onboardingDone = false

    func body(content: Content) -> some View {
        content.task {
            guard !onboardingDone else { return }
            openWindow(id: "onboarding")
            NSApp.activate()
        }
    }
}
