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
        _model = State(initialValue: model)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.flashing ? "checkmark.circle" : "text.viewfinder")
        }
        .menuBarExtraStyle(.menu)
        Settings {
            Text("設定")
        }
    }
}
