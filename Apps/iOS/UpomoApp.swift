import AudioToolbox
import SwiftUI
import UIKit
import UpomoCore

@main
struct UpomoApp: App {
    @State private var controller: TimerController
    @State private var sync: SyncService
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
        _sync = State(initialValue: SyncService(controller: controller))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller, sync: sync)
                .task {
                    controller.onChange = { [liveActivity, controller, sync] changes in
                        liveActivity.update(from: controller.app, now: controller.now)
                        sync.broadcast(changes)
                    }
                    controller.start()
                    liveActivity.update(from: controller.app, now: controller.now)
                }
        }
        .onChange(of: scenePhase, initial: true) {
            // Catch up on phases that ended while backgrounded, and refresh the Live Activity.
            controller.tick()
            liveActivity.update(from: controller.app, now: controller.now)
            // Multipeer connections don't survive suspension; reconnect (and fully resync) when active.
            if scenePhase == .active { sync.start() } else if scenePhase == .background { sync.stop() }
        }
    }
}

struct ContentView: View {
    let controller: TimerController
    let sync: SyncService

    var body: some View {
        TabView {
            TimerTab(controller: controller, sync: sync)
                .tabItem { Label("Timer", systemImage: "timer") }
            NavigationStack {
                StatsView(controller: controller)
                    .navigationTitle("Stats")
            }
            .tabItem { Label("Stats", systemImage: "chart.bar") }
        }
    }
}

private struct TimerTab: View {
    let controller: TimerController
    let sync: SyncService
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack {
                Spacer()
                TimerControlsView(controller: controller, clockSize: 88)
                Spacer()
                VStack(spacing: 4) {
                    Text("Profile: \(controller.settings.name)")
                    if !sync.connectedPeers.isEmpty {
                        Label("Synced with \(sync.connectedPeers.joined(separator: ", "))", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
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
                    SettingsView(controller: controller, sync: sync)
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
