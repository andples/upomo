import Foundation
import UpomoCore
import UserNotifications

/// Schedules the banner events of a `NudgePlanner` timeline as local notifications, so they
/// fire on time even if the app is suspended or offline.
@MainActor
final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private(set) var authorized: Bool?

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorization() async {
        authorized = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces all pending upomo notifications with the banner events in `events`.
    func reschedule(_ events: [NudgeEvent], settings: UpomoSettings, now: Date) {
        center.removeAllPendingNotificationRequests()
        for (index, event) in events.enumerated() where event.banner {
            let text = TimerDisplay.notification(for: event, settings: settings)
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.body = text.body
            content.sound = event.sound == .none ? nil : .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, event.date.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: "upomo.\(index)", content: content, trigger: trigger))
        }
    }

    /// Clears banners already shown, e.g. once the user acts on the timer.
    func clearDelivered() {
        center.removeAllDeliveredNotifications()
    }

    // Show banners even while the app is frontmost (a menu bar app often is).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
