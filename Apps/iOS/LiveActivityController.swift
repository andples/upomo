import ActivityKit
import Foundation
import OSLog
import UpomoCore

private let log = Logger(subsystem: "dev.andples.upomo", category: "liveActivity")

/// Keeps exactly one Live Activity in step with the timer: started when a phase runs or waits,
/// updated on every change, ended when the timer is stopped.
@MainActor
final class LiveActivityController {
    private var lastSnapshot: LiveActivitySnapshot??
    /// Updates run one after another so an end and a new start can't interleave.
    private var pending: Task<Void, Never>?

    func update(from app: AppState, now: Date) {
        let snapshot = LiveActivitySnapshot.make(for: app.timer, settings: app.settings, deviceID: app.deviceID, now: now)
        guard lastSnapshot != .some(snapshot) else { return }
        lastSnapshot = snapshot
        let previous = pending
        pending = Task {
            await previous?.value
            await apply(snapshot)
        }
    }

    private func apply(_ snapshot: LiveActivitySnapshot?) async {
        let activities = Activity<UpomoActivityAttributes>.activities
        guard let snapshot else {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }

        let content = ActivityContent(state: snapshot, staleDate: snapshot.staleDate, relevanceScore: 1)
        if let current = activities.first {
            await current.update(content)
            // Only one activity should ever exist; clean up strays (e.g. after a crash).
            for extra in activities.dropFirst() {
                await extra.end(nil, dismissalPolicy: .immediate)
            }
        } else {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                log.info("Live Activities are disabled for upomo")
                return
            }
            do {
                _ = try Activity.request(attributes: UpomoActivityAttributes(), content: content, pushType: nil)
            } catch {
                log.error("Couldn't start Live Activity: \(error.localizedDescription)")
            }
        }
    }
}
