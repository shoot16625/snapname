import SwiftUI

@main
struct SnapnameApp: App {
    init() {
        Warmup.run()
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
