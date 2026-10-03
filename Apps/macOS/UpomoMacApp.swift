import AppKit
import SwiftUI
import UpomoCore

/// Menu bar only (LSUIElement): everything is driven by `AppDelegate`'s status item.
@main
struct UpomoMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // A scene is required; the real UI lives in the status item and its windows.
        SwiftUI.Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: TimerController!
    private var sync: SyncService!
    private var statusItem: StatusItemController!
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store: FileStore?
        do {
            store = try FileStore.applicationSupport()
        } catch {
            store = nil
            NSLog("upomo: no Application Support directory, running without persistence: \(error)")
        }
        controller = TimerController(
            store: store,
            deviceID: DeviceID.current,
            notifications: NotificationScheduler(),
            feedback: MacFeedback()
        )
        sync = SyncService(controller: controller)
        statusItem = StatusItemController(
            controller: controller,
            sync: sync,
            openSettings: { [weak self] in self?.showSettings() },
            quit: { NSApp.terminate(nil) }
        )
        controller.onUpdate = { [weak self] in self?.statusItem.refresh() }
        controller.onChange = { [weak self] changes in self?.sync.broadcast(changes) }
        controller.start()
        sync.start()

        // Catch up immediately after the Mac wakes rather than on the next tick.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.tick() }
        }
    }

    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(controller: controller, sync: sync)))
            window.title = "upomo Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 520, height: 680))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

/// Plays phase-end sounds and trackpad haptics while the app runs.
@MainActor
struct MacFeedback: FeedbackPlayer {
    func play(_ sound: UpomoSettings.AlertSound) {
        switch sound {
        case .none: break
        case .soft: NSSound(named: "Tink")?.play()
        case .standard: NSSound(named: "Glass")?.play()
        }
    }

    func haptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
