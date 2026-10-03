import Foundation
import Observation
import UpomoCore

/// `Settings` collides with SwiftUI's `Settings` scene on macOS.
typealias UpomoSettings = UpomoCore.Settings

/// Plays in-app feedback for timeline events (sound, haptics). Platform-specific.
@MainActor
protocol FeedbackPlayer {
    func play(_ sound: UpomoSettings.AlertSound)
    func haptic()
}

extension FeedbackPlayer {
    func present(_ event: NudgeEvent) {
        // Banner notifications carry their own sound.
        if !event.banner && event.sound != .none { play(event.sound) }
        if event.haptic { haptic() }
    }
}

enum DeviceID {
    /// A random ID generated once per install; identifies this device's writes for sync.
    static var current: String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

/// The app-side owner of `AppState`: ticks the clock, persists changes, schedules notifications
/// and plays feedback. Views observe it.
@MainActor
@Observable
final class TimerController {
    private(set) var app: AppState
    /// The time views render against; refreshed every tick.
    private(set) var now: Date
    /// The last persistence or import problem, for display.
    var lastError: String?
    /// Called after every tick or change (e.g. to redraw the Mac status item).
    @ObservationIgnored var onUpdate: (() -> Void)?
    /// Called when state, profiles or history actually changed (e.g. to update the Live Activity).
    @ObservationIgnored var onChange: ((AppState.Changes) -> Void)?

    @ObservationIgnored private let store: FileStore?
    @ObservationIgnored let notifications: NotificationScheduler
    @ObservationIgnored private let feedback: FeedbackPlayer
    @ObservationIgnored private var ticker: Timer?

    init(store: FileStore?, deviceID: String, notifications: NotificationScheduler, feedback: FeedbackPlayer) {
        let now = Date()
        self.app = store?.load(deviceID: deviceID, now: now) ?? AppState(deviceID: deviceID, now: now)
        self.now = now
        self.store = store
        self.notifications = notifications
        self.feedback = feedback
    }

    var settings: UpomoSettings { app.settings }
    var indicator: IndicatorStyle { TimerDisplay.indicator(for: app.timer, settings: settings, now: now) }
    var status: TimerStatus { app.timer.status(at: now) }
    var remaining: TimeInterval { TimerDisplay.displayedRemaining(app.timer, settings: settings, now: now) }

    /// Starts the 1-second clock. Catches up immediately (e.g. after the app was quit mid-phase).
    func start() {
        ticker?.invalidate()
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        ticker.tolerance = 0.1
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
        tick()
        rescheduleNotifications()
        Task { await notifications.requestAuthorization() }
    }

    func tick() {
        now = Date()
        let (events, changes) = app.tick(now: now)
        events.forEach(feedback.present)
        commit(changes)
    }

    func perform(_ action: TimerAction) {
        now = Date()
        let changes = app.perform(action, now: now)
        if !changes.isEmpty { notifications.clearDelivered() }
        commit(changes)
    }

    // MARK: Settings and profiles

    func updateSettings(_ update: (inout UpomoSettings) -> Void) {
        commit(app.updateSettings(update))
    }

    func updateLibrary(_ update: (inout ProfileLibrary) -> Void) {
        commit(app.updateLibrary(update))
    }

    func importSettings(from data: Data) throws {
        commit(app.importProfiles(try SettingsIO.importFile(data)))
    }

    /// Applies a snapshot received from another device.
    func merge(_ snapshot: SyncSnapshot) {
        now = Date()
        commit(app.merge(snapshot))
    }

    func exportActiveProfile() throws -> Data { try SettingsIO.export(settings) }
    func exportAllProfiles() throws -> Data { try SettingsIO.export(app.library) }

    // MARK: Internals

    private func commit(_ changes: AppState.Changes) {
        if !changes.isEmpty {
            do {
                try store?.save(app, changes: changes)
            } catch {
                lastError = "Couldn't save: \(error.localizedDescription)"
            }
            if changes.contains(.timer) || changes.contains(.library) {
                rescheduleNotifications()
            }
            onChange?(changes)
        }
        onUpdate?()
    }

    private func rescheduleNotifications() {
        notifications.reschedule(app.planner.timeline(for: app.timer, now: now), settings: settings, now: now)
    }
}
