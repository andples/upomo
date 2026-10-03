import ActivityKit
import UpomoCore

/// Shared by the iOS app (which starts and updates the activity) and the widget extension (which draws it).
/// All content lives in the state, so one activity follows the timer through every phase.
struct UpomoActivityAttributes: ActivityAttributes {
    typealias ContentState = LiveActivitySnapshot
}
