import Foundation

public enum TimerAction: String, Codable, Sendable, CaseIterable {
    case start, pause, resume, skip, stop
}

/// The outcome of a transition: the new state plus any blocks it finished, to append to history.
public struct TimerTransition: Equatable, Sendable {
    public var state: TimerState
    public var sessions: [Session]

    public init(state: TimerState, sessions: [Session] = []) {
        self.state = state
        self.sessions = sessions
    }
}

/// Pure timer transitions. No clocks, no side effects: callers pass `now` and persist the result.
///
/// Every action first catches the state up with `advance`, so phases that ended while the
/// app was asleep are recorded before the action applies. Actions that don't apply in the
/// current status leave the state untouched (including `updatedAt`, so sync isn't disturbed).
public struct TimerEngine: Sendable {
    public var settings: Settings
    public var deviceID: String

    /// Upper bound on phases replayed by one `advance`, to stay bounded after very long sleeps.
    static let maxCatchUpPhases = 2_000

    public init(settings: Settings, deviceID: String) {
        self.settings = settings
        self.deviceID = deviceID
    }

    public func perform(_ action: TimerAction, on state: TimerState, now: Date) -> TimerTransition {
        switch action {
        case .start: start(state, now: now)
        case .pause: pause(state, now: now)
        case .resume: resume(state, now: now)
        case .skip: skip(state, now: now)
        case .stop: stop(state, now: now)
        }
    }

    /// Records every phase whose end has passed and moves on, auto-starting phases per settings.
    ///
    /// Automatic transitions are stamped with the phase end time rather than `now`, so a device that
    /// catches up late never overrides a user action taken elsewhere after the phase ended.
    ///
    /// If the timer has been left alone for longer than `resetAfterMin` (see `resetDate`), the set is
    /// reset at that moment: phases finished before then are recorded as usual, the phase in progress
    /// is recorded as unfinished, and the timer goes back to a fresh first focus block with no nudges.
    public func advance(_ state: TimerState, now: Date) -> TimerTransition {
        var state = state
        var sessions: [Session] = []
        var replayed = 0
        while replayed < Self.maxCatchUpPhases {
            let end = state.pausedAt == nil && state.duration > 0 ? state.endDate : nil
            if let reset = resetDate(for: state), reset <= now, end.map({ reset < $0 }) ?? true {
                // A phase cut off before it ran at all isn't worth a history entry.
                if state.startedAt != nil, state.elapsed(at: reset) > 0 {
                    sessions.append(session(for: state, endedAt: reset, completed: false))
                }
                state = .initial(settings: settings, now: reset, deviceID: deviceID)
                break
            }
            guard let end, end <= now else { break }
            sessions.append(session(for: state, endedAt: end, completed: true))
            state = nextPhase(after: state, endedAt: end)
            stamp(&state, at: end)
            replayed += 1
        }
        return TimerTransition(state: state, sessions: sessions)
    }

    /// When the current state will be reset for inactivity, if it will:
    /// - waiting for Start: `resetAfterMin` after the previous phase ended;
    /// - paused: `resetAfterMin` after pausing;
    /// - running a phase that started by itself (auto-start) since the last button press:
    ///   `resetAfterMin` after that press.
    /// A phase you started yourself is never cut off while it runs.
    public func resetDate(for state: TimerState) -> Date? {
        let d = settings.durations
        guard d.resetAfterInactivity, d.resetAfterMin > 0 else { return nil }
        let limit = d.resetAfterMin * 60
        guard let startedAt = state.startedAt else { return state.idleSince.map { $0 + limit } }
        if let pausedAt = state.pausedAt { return pausedAt + limit }
        if let lastAction = state.lastActionAt, lastAction < startedAt { return lastAction + limit }
        return nil
    }

    public func start(_ state: TimerState, now: Date) -> TimerTransition {
        var t = advance(state, now: now)
        guard t.state.status(at: now) == .notStarted else { return t }
        t.state.duration = settings.durations.duration(for: t.state.phase)
        t.state.startedAt = now
        t.state.startedBy = deviceID
        t.state.idleSince = nil
        t.state.lastActionAt = now
        stamp(&t.state, at: now)
        return t
    }

    public func pause(_ state: TimerState, now: Date) -> TimerTransition {
        var t = advance(state, now: now)
        guard t.state.status(at: now) == .running else { return t }
        t.state.pausedAt = now
        t.state.pausedByIdle = false
        t.state.lastActionAt = now
        stamp(&t.state, at: now)
        return t
    }

    public func resume(_ state: TimerState, now: Date) -> TimerTransition {
        var t = advance(state, now: now)
        guard let pausedAt = t.state.pausedAt else { return t }
        t.state.pausedTotal += max(0, now.timeIntervalSince(pausedAt))
        t.state.pausedAt = nil
        t.state.pausedByIdle = false
        t.state.lastActionAt = now
        stamp(&t.state, at: now)
        return t
    }

    /// Pauses because you stepped away (`settings.idlePause`), backdated to when you left.
    ///
    /// You left at the latest of `lastInputAt` (last keyboard or mouse input, or when the Mac went to
    /// sleep), the last button press on any device and the phase's start, so a resume elsewhere is
    /// never undone. Acts only once that is at least `afterMin` ago and the phase was running then
    /// and is eligible (work, or breaks with `duringBreaks`). If you left during a phase that isn't
    /// eligible, the first eligible phase that started by itself after it is paused at its start.
    /// Phases that finished before the pause are recorded as usual first.
    ///
    /// The pause is automatic: it doesn't count as a button press (`lastActionAt` is untouched) and
    /// sets `pausedByIdle`. It is stamped at `now` for sync, but the reset after inactivity counts
    /// from the backdated pause, so it may apply straight away.
    public func idlePause(_ state: TimerState, lastInputAt: Date?, now: Date) -> TimerTransition {
        let idle = settings.idlePause
        guard idle.enabled, idle.afterMin > 0,
              let leftAt = [lastInputAt, state.lastActionAt, state.startedAt].compactMap({ $0 }).max(),
              now.timeIntervalSince(leftAt) >= idle.afterMin * 60 else { return advance(state, now: now) }
        var t = advance(state, now: leftAt)
        // Left during a phase that keeps running (a break, by default): pause the first eligible
        // phase that started by itself after it, so blocks you were away for aren't counted.
        var pauseAt = leftAt
        var steps = 0
        while t.state.status(at: pauseAt) == .running, !idle.applies(to: t.state.phase),
              let end = t.state.endDate, end <= now, steps < Self.maxCatchUpPhases {
            let next = advance(t.state, now: end)
            t = TimerTransition(state: next.state, sessions: t.sessions + next.sessions)
            pauseAt = end
            steps += 1
        }
        guard t.state.status(at: pauseAt) == .running, idle.applies(to: t.state.phase) else { return advance(state, now: now) }
        t.state.pausedAt = pauseAt
        t.state.pausedByIdle = true
        stamp(&t.state, at: now)
        let rest = advance(t.state, now: now)
        return TimerTransition(state: rest.state, sessions: t.sessions + rest.sessions)
    }

    /// Resumes an automatic pause when you're back (`idlePause.autoResume`). Never resumes a pause you made.
    public func idleResume(_ state: TimerState, now: Date) -> TimerTransition {
        let t = advance(state, now: now)
        let idle = settings.idlePause
        guard idle.enabled, idle.autoResume, t.state.pausedAt != nil, t.state.pausedByIdle else { return t }
        return resume(state, now: now)
    }

    /// Ends the current phase now (recording it as incomplete if it had started) and moves to the next.
    public func skip(_ state: TimerState, now: Date) -> TimerTransition {
        var t = advance(state, now: now)
        if t.state.startedAt != nil {
            t.sessions.append(session(for: t.state, endedAt: now, completed: false))
        }
        t.state = nextPhase(after: t.state, endedAt: now)
        t.state.lastActionAt = now
        stamp(&t.state, at: now)
        return t
    }

    /// Abandons the current phase (recording it as incomplete if it had started) and resets to a fresh set.
    /// No idle nudges follow a stop.
    public func stop(_ state: TimerState, now: Date) -> TimerTransition {
        var t = advance(state, now: now)
        let fresh = TimerState.initial(settings: settings, now: now, deviceID: deviceID)
        let isAlreadyReset = t.state.phase == .work && t.state.cycleIndex == 0
            && t.state.startedAt == nil && t.state.idleSince == nil
        guard !isAlreadyReset else { return t }
        if t.state.startedAt != nil {
            t.sessions.append(session(for: t.state, endedAt: now, completed: false))
        }
        t.state = fresh
        return t
    }

    // MARK: - Helpers

    /// The phase that follows `state`, either started at `endedAt` (auto-start) or waiting with `idleSince`.
    func nextPhase(after state: TimerState, endedAt: Date) -> TimerState {
        let durations = settings.durations
        let every = max(1, durations.longBreakEvery)
        var phase: Phase
        var cycleIndex = state.cycleIndex

        switch state.phase {
        case .work:
            cycleIndex += 1
            if cycleIndex >= every {
                if durations.longBreakEnabled {
                    phase = .longBreak
                } else {
                    phase = .shortBreak
                    cycleIndex = 0
                }
            } else {
                phase = .shortBreak
            }
        case .shortBreak:
            phase = .work
        case .longBreak:
            phase = .work
            cycleIndex = 0
        }

        var next = TimerState(
            phase: phase,
            cycleIndex: cycleIndex,
            duration: durations.duration(for: phase),
            updatedAt: state.updatedAt,
            updatedBy: state.updatedBy,
            startedBy: state.startedBy,
            lastActionAt: state.lastActionAt
        )
        if settings.autoStarts(phase) {
            next.startedAt = endedAt
        } else {
            next.idleSince = endedAt
        }
        return next
    }

    func session(for state: TimerState, endedAt: Date, completed: Bool) -> Session {
        let startedAt = state.startedAt ?? endedAt
        return Session(
            id: Session.blockID(phase: state.phase, startedAt: startedAt),
            phase: state.phase,
            startedAt: startedAt,
            endedAt: endedAt,
            plannedDuration: state.duration,
            activeDuration: completed ? state.duration : state.elapsed(at: endedAt),
            completed: completed,
            deviceID: deviceID
        )
    }

    private func stamp(_ state: inout TimerState, at date: Date) {
        state.updatedAt = date
        state.updatedBy = deviceID
    }
}
