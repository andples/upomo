import SwiftUI
import UpomoCore

// Placeholder until milestone 3 (iPhone app and Live Activity).
@main
struct UpomoApp: App {
    var body: some Scene {
        WindowGroup {
            Text("upomo — \(Int(UpomoCore.Settings.default.durations.workMin)) min focus")
        }
    }
}
