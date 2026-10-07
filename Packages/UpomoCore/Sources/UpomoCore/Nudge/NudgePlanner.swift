import Foundation

/// Something a device should present at a given time: a phase end or an idle-nudge step.
public struct NudgeEvent: Equatable, Sendable {
    public enum Trigger: Equatable, Sendable {
        /// `ended` finished and `next` follows (already running if it auto-starts).
        case phaseEnd(ended: Phase, next: Phase)
        /// Step `index` of `Settings.idleNudge`.
        case idle(stepIndex: Int)
    }

    public var date: Date
    public var trigger: Trigger
    /// Hex colour to tint the indicator with, if this event changes colour via an idle step.
    public var color: String?
    public var banner: Bool
    public var sound: Settings.AlertSound
    public var haptic: Bool

    public init(date: Date, trigger: Trigger, color: String? = nil, banner: Bool, sound: Settings.AlertSound, haptic: Bool) {
        self.date = date
        self.trigger = trigger
        self.color = color
        self.banner = banner
        self.sound = sound
        self.haptic = haptic
    }
}

/// How the menu bar title / Live Activity should look right now.
public enum TimerIndicator: Equatable, Sendable {
    /// Stopped, nothing pending.
    case idle
    case running(Phase)
    case paused(Phase)
    /// A phase ended and `next` waits to be started; `highlight` is the phase-end colour change.
    case ready(next: Phase, highlight: Bool)
    /// An idle colour nudge is active.
    case nudge(color: String)
}

/// Turns timer state + settings into a timeline of nudges. Each device schedules its own
/// local notifications from this timeline, so alerts work offline.
public struct NudgePlanner: Sendable {
    /// iOS allows 64 pending local notifications per app; keep headroom.
    public static let defaultMaxEvents = 60

    public var settings: Settings
    public var maxEvents: Int
    /// How far ahead to plan.
    public var horizon: TimeInterval

    public init(settings: Settings, maxEvents: Int = defaultMaxEvents, horizon: TimeInterval = 24 * 60 * 60) {
        self.settings = settings
        self.maxEvents = maxEvents
        self.horizon = horizon
    }

    private var engine: TimerEngine { TimerEngine(settings: settings, deviceID: "planner") }

    /// Future events (strictly after `now`), sorted by date.
    public func timeline(for state: TimerState, now: Date) -> [NudgeEvent] {
        let end = now + horizon
        var events: [NudgeEvent] = []
        var state = engine.advance(state, now: now).state
        // Nothing is planned past a reset for inactivity.
        var cutoff: Date?

        // Follow auto-started phases forward until one waits for the user.
        while state.pausedAt == nil, let phaseEnd = state.endDate, phaseEnd <= end, events.count < maxEvents,
              state.duration > 0 {
            if let reset = engine.resetDate(for: state), reset < phaseEnd {
                cutoff = reset
                break
            }
            let next = engine.nextPhase(after: state, endedAt: phaseEnd)
            events.append(phaseEndEvent(ended: state.phase, next: next.phase, at: phaseEnd))
            state = next
        }

        if cutoff == nil, state.startedAt == nil, let idleSince = state.idleSince {
            cutoff = engine.resetDate(for: state)
            events += idleEvents(since: idleSince, after: now, until: end)
        }

        return Array(events.filter { event in event.date > now && event.date <= end && (cutoff.map { event.date < $0 } ?? true) }
            .sorted { $0.date < $1.date }
            .prefix(maxEvents))
    }

    public func indicator(for state: TimerState, now: Date) -> TimerIndicator {
        let state = engine.advance(state, now: now).state
        switch state.status(at: now) {
        case .running, .overdue: return .running(state.phase)
        case .paused: return .paused(state.phase)
        case .notStarted:
            guard let idleSince = state.idleSince else { return .idle }
            let activeColor = settings.idleNudge
                .filter { $0.enabled && $0.type == .color && idleSince + $0.afterMin * 60 <= now }
                .max { $0.afterMin < $1.afterMin }
            if let activeColor { return .nudge(color: activeColor.color) }
            return .ready(next: state.phase, highlight: settings.phaseEnd.color)
        }
    }

    /// When the first idle colour step after the current phase will apply, if the next phase waits for the user.
    /// The iPhone uses this as the Live Activity `staleDate` to turn yellow without a server.
    public func colorNudgeDate(for state: TimerState, now: Date) -> Date? {
        colorNudge(for: state, now: now)?.date
    }

    /// The first idle colour step (its date and colour) following the current phase, if any.
    public func colorNudge(for state: TimerState, now: Date) -> (date: Date, color: String)? {
        guard let firstColor = settings.idleNudge
            .filter({ $0.enabled && $0.type == .color })
            .min(by: { $0.afterMin < $1.afterMin }) else { return nil }
        let state = engine.advance(state, now: now).state
        // The state that will be waiting for the user, and when its wait began.
        let waiting: TimerState
        if state.startedAt == nil {
            guard state.idleSince != nil else { return nil }
            waiting = state
        } else {
            // A paused phase has no end yet.
            guard state.pausedAt == nil, let end = state.endDate else { return nil }
            waiting = engine.nextPhase(after: state, endedAt: end)
            guard waiting.startedAt == nil else { return nil }
        }
        let date = waiting.idleSince! + firstColor.afterMin * 60
        // No colour nudge if the set resets for inactivity first.
        if let reset = engine.resetDate(for: waiting), reset <= date { return nil }
        return (date, firstColor.color)
    }

    // MARK: - Helpers

    private func phaseEndEvent(ended: Phase, next: Phase, at date: Date) -> NudgeEvent {
        let p = settings.phaseEnd
        return NudgeEvent(
            date: date,
            trigger: .phaseEnd(ended: ended, next: next),
            banner: p.banner,
            sound: p.sound,
            haptic: p.haptic
        )
    }

    private func idleEvents(since idleSince: Date, after now: Date, until end: Date) -> [NudgeEvent] {
        var events: [NudgeEvent] = []
        for (index, step) in settings.idleNudge.enumerated() where step.enabled {
            var date = idleSince + step.afterMin * 60
            let interval = step.repeatEveryMin * 60
            if step.repeats, interval > 0, date <= now {
                // Skip repeats that are already in the past.
                date += (floor(now.timeIntervalSince(date) / interval) + 1) * interval
            }
            repeat {
                guard date <= end else { break }
                events.append(NudgeEvent(
                    date: date,
                    trigger: .idle(stepIndex: index),
                    color: step.type == .color ? step.color : nil,
                    banner: step.type == .banner,
                    sound: step.sound ? .standard : .none,
                    haptic: step.sound
                ))
                date += interval
            } while step.repeats && interval > 0 && events.count < maxEvents
        }
        return events
    }
}
