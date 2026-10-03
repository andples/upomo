import SwiftUI
import UpomoCore

// Placeholder until milestone 2 (menu bar app with NSStatusItem).
@main
struct UpomoMacApp: App {
    var body: some Scene {
        MenuBarExtra("upomo", systemImage: "timer") {
            Text("\(Int(UpomoCore.Settings.default.durations.workMin)) min focus")
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}
