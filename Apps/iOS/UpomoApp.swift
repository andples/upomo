import AudioToolbox
import SwiftUI
import UIKit
import UpomoCore

@main
struct UpomoApp: App {
    @State private var controller: TimerController
    private let liveActivity = LiveActivityController()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = try? FileStore.applicationSupport()
        let controller = TimerController(
            store: store,
            deviceID: DeviceID.current,
            notifications: NotificationScheduler(),
            feedback: PhoneFeedback()
        )
        _controller = State(initialValue: controller)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .task {
                    controller.onChange = { [liveActivity, controller] _ in
                        liveActivity.update(from: controller.app, now: controller.now)
                    }
                    controller.start()
                    liveActivity.update(from: controller.app, now: controller.now)
                }
        }
        .onChange(of: scenePhase) {
            // Catch up on phases that ended while backgrounded, and refresh the Live Activity.
            controller.tick()
            liveActivity.update(from: controller.app, now: controller.now)
        }
    }
}

struct ContentView: View {
    let controller: TimerController
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack {
                Spacer()
                TimerControlsView(controller: controller, clockSize: 88)
                Spacer()
                Text("Profile: \(controller.settings.name)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView(controller: controller)
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showSettings = false }
                            }
                        }
                }
            }
        }
    }
}

/// Phase-end chime and haptic while the app is open. In the background, only notifications
/// (with "Banner notification" on) can make a sound; the Live Activity still shows the countdown.
@MainActor
struct PhoneFeedback: FeedbackPlayer {
    func play(_ sound: UpomoSettings.AlertSound) {
        switch sound {
        case .none: break
        case .soft: AudioServicesPlaySystemSound(1057) // "Tink"
        case .standard: AudioServicesPlaySystemSound(1005) // "Alarm"
        }
    }

    func haptic() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
