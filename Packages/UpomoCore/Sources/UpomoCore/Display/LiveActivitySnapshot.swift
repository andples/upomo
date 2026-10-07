import Foundation

/// The content of the iPhone Live Activity (Lock Screen + Dynamic Island), as plain data.
///
/// The widget can't run code on a schedule, so everything time-based is expressed as dates the
/// system renders by itself: the countdown via `Text(timerInterval:)`, and the yellow idle
/// nudge via `staleDate` (the widget draws `nudgeColor` once `context.isStale`).
public struct LiveActivitySnapshot: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, Hashable, Sendable {
        /// Counting down to `endDate`.
        case running
        /// Frozen with `remaining` left.
        case paused
        /// The previous phase ended; `phase` is the one waiting to be started.
        case waiting
    }

    public var mode: Mode
    public var phase: Phase
    /// Countdown interval when running. The start folds in pauses, so `start...end` spans exactly the phase length.
    public var countdownStart: Date?
    public var endDate: Date?
    /// Time left when paused, or the waiting phase's length.
    public var remaining: TimeInterval
    public var cycleIndex: Int
    public var cycleTotal: Int
    /// Phase-end highlight while waiting, if enabled.
    public var highlightColor: String?
    /// When the idle colour nudge applies; use as the activity's `staleDate`.
    public var staleDate: Date?
    /// Colour to draw once stale.
    public var nudgeColor: String?
    public var showSeconds: Bool

    public init(
        mode: Mode,
        phase: Phase,
        countdownStart: Date? = nil,
        endDate: Date? = nil,
        remaining: TimeInterval,
        cycleIndex: Int,
        cycleTotal: Int,
        highlightColor: String? = nil,
        staleDate: Date? = nil,
        nudgeColor: String? = nil,
        showSeconds: Bool = true
    ) {
        self.mode = mode
        self.phase = phase
        self.countdownStart = countdownStart
        self.endDate = endDate
        self.remaining = remaining
        self.cycleIndex = cycleIndex
        self.cycleTotal = cycleTotal
        self.highlightColor = highlightColor
        self.staleDate = staleDate
        self.nudgeColor = nudgeColor
        self.showSeconds = showSeconds
    }

    public var phaseName: String { TimerDisplay.phaseName(phase) }

    /// The Live Activity for `state` on device `deviceID`, or `nil` when none should show: the timer
    /// is stopped, Live Activities are off, or (by default) the run was started on another device.
    public static func make(for state: TimerState, settings: Settings, deviceID: String, now: Date) -> LiveActivitySnapshot? {
        switch settings.display.liveActivity {
        case .off: return nil
        case .startedOnThisDevice where state.startedBy != deviceID: return nil
        case .always, .startedOnThisDevice: break
        }
        let state = TimerEngine(settings: settings, deviceID: "live-activity").advance(state, now: now).state
        let planner = NudgePlanner(settings: settings)
        let nudge = planner.colorNudge(for: state, now: now)
        var snapshot = LiveActivitySnapshot(
            mode: .running,
            phase: state.phase,
            remaining: TimerDisplay.displayedRemaining(state, settings: settings, now: now),
            cycleIndex: state.cycleIndex,
            cycleTotal: max(1, settings.durations.longBreakEvery),
            staleDate: nudge?.date,
            nudgeColor: nudge?.color,
            showSeconds: settings.display.showSeconds
        )

        switch state.status(at: now) {
        case .running, .overdue:
            guard let end = state.endDate else { return nil }
            snapshot.countdownStart = end - state.duration
            snapshot.endDate = end
        case .paused:
            snapshot.mode = .paused
        case .notStarted:
            guard state.idleSince != nil else { return nil }
            snapshot.mode = .waiting
            snapshot.highlightColor = settings.phaseEnd.color ? settings.phaseEnd.highlightColor : nil
        }
        return snapshot
    }
}
