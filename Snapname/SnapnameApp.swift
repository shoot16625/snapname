import SwiftUI

@main
struct SnapnameApp: App {
    @State private var model: AppModel

    init() {
        Warmup.run()
        let model = AppModel()
        model.start()
        _model = State(initialValue: model)
    }

    var body: some Scene {
        MenuBarExtra("snapname", systemImage: "text.viewfinder") {
            Button("終了") { NSApplication.shared.terminate(nil) }
        }
        Settings {
            Text("設定")
        }
    }
}
