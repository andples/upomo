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
    private var hotKey: GlobalHotKey!
    /// Colours from the utheme theme switcher (settings.display.theme).
    private let theme = ThemeStore()
    private var windows: [String: NSWindow] = [:]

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
            theme: theme,
            openSettings: { [weak self] in self?.showSettings() },
            openStats: { [weak self] in self?.showStats() },
            quit: { NSApp.terminate(nil) }
        )
        hotKey = GlobalHotKey { [weak self] in self?.statusItem.toggle() }
        registerHotKey()
        theme.onChange = { [weak self] colors in self?.applyTheme(colors) }
        theme.update(controller.settings.display.theme)
        controller.onUpdate = { [weak self] in
            guard let self else { return }
            statusItem.refresh()
            theme.update(controller.settings.display.theme)
        }
        controller.onChange = { [weak self] changes in
            self?.sync.broadcast(changes)
            if changes.contains(.library) { self?.registerHotKey() }
        }
        // Pause when you step away from the Mac (settings.idlePause).
        controller.lastInputAt = { InputActivity.lastInputAt() }
        controller.start()
        sync.start()

        // Sleeping counts as stepping away from that moment; the pause is applied on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.willSleep() }
        }
        // Catch up immediately after the Mac wakes rather than on the next tick, and reconnect sync.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.controller.tick()
                // Network connections don't survive sleep; reconnect sync straight away.
                self?.sync.reconnect()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.sync.connectedPeers.isEmpty else { return }
                self.sync.reconnect()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        theme.stop()
    }

    private func applyTheme(_ colors: ThemeColors?) {
        statusItem.applyTheme(colors)
        for window in windows.values { style(window, colors) }
    }

    private func style(_ window: NSWindow, _ colors: ThemeColors?) {
        window.appearance = .matching(colors)
        window.backgroundColor = colors.map { NSColor($0.background) } ?? .windowBackgroundColor
    }

    private func registerHotKey() {
        let shortcut = controller.settings.shortcuts.openMenu
        if !hotKey.register(shortcut) {
            controller.lastError = "Couldn't use \(KeyShortcut(shortcut)?.display ?? shortcut) to open the timer: another app may already use it."
        }
    }

    private func showSettings() {
        showWindow("settings", title: "upomo Settings", size: NSSize(width: 560, height: 620)) {
            SettingsView(controller: controller, sync: sync)
        }
    }

    private func showStats() {
        showWindow("stats", title: "upomo Stats", size: NSSize(width: 560, height: 760)) {
            StatsView(controller: controller)
        }
    }

    /// Opens (or brings forward) a single window per `id`. Menu bar apps must activate first.
    private func showWindow<Content: View>(_ id: String, title: String, size: NSSize, content: () -> Content) {
        let window = windows[id] ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ThemedRoot(theme: theme, content: content)))
            window.title = title
            window.identifier = NSUserInterfaceItemIdentifier(id)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(size)
            window.isReleasedWhenClosed = false
            window.center()
            style(window, theme.colors)
            windows[id] = window
            return window
        }()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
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
