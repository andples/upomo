import Foundation

public enum Phase: String, Codable, Sendable, CaseIterable {
    case work
    case shortBreak
    case longBreak

    public var isBreak: Bool { self != .work }
}

/// What the timer is doing at a given instant.
public enum TimerStatus: Equatable, Sendable {
    /// The current phase has not been started. `idleSince` is set when a previous phase ended.
    case notStarted
    case running
    case paused
    /// The phase's end date has passed but `TimerEngine.advance` has not run yet.
    case overdue
}

/// The live timer, shared between devices.
///
/// Timers are timestamps: every device derives the remaining time from
/// `startedAt + duration + pausedTotal - now`, so nothing ticks over the network.
public struct TimerState: Codable, Equatable, Sendable {
    public var phase: Phase
    /// Work blocks finished (or skipped) in the current set; drives long-break cycling.
    public var cycleIndex: Int
    /// Planned length of the current phase.
    public var duration: TimeInterval
    /// When the current phase was started; `nil` until started.
    public var startedAt: Date?
    /// When the current pause began; `nil` unless paused.
    public var pausedAt: Date?
    /// Time spent in completed pauses during the current phase.
    public var pausedTotal: TimeInterval
    /// When the previous phase ended while this one is waiting to be started. Drives idle nudges.
    public var idleSince: Date?
    public var updatedAt: Date
    public var updatedBy: String
    /// The device that started the current run of phases. Carried through phases that follow
    /// (auto-started or waiting) until another device starts one, or the timer is stopped.
    public var startedBy: String?
    /// The last time someone pressed a timer button (start, pause, resume, skip, stop).
    /// Automatic phase changes don't count; drives the reset after inactivity.
    public var lastActionAt: Date?
    /// The current pause was made automatically because you stepped away from the Mac, so it may
    /// be resumed automatically too. `false` for pauses you made and when not paused.
    public var pausedByIdle: Bool

    public init(
        phase: Phase = .work,
        cycleIndex: Int = 0,
        duration: TimeInterval,
        startedAt: Date? = nil,
        pausedAt: Date? = nil,
        pausedTotal: TimeInterval = 0,
        idleSince: Date? = nil,
        updatedAt: Date,
        updatedBy: String,
        startedBy: String? = nil,
        lastActionAt: Date? = nil,
        pausedByIdle: Bool = false
    ) {
        self.phase = phase
        self.cycleIndex = cycleIndex
        self.duration = duration
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.pausedTotal = pausedTotal
        self.idleSince = idleSince
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.startedBy = startedBy
        self.lastActionAt = lastActionAt
        self.pausedByIdle = pausedByIdle
    }

    /// State files and sync messages written before a field existed still decode.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = try c.decode(Phase.self, forKey: .phase)
        cycleIndex = try c.decode(Int.self, forKey: .cycleIndex)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        pausedAt = try c.decodeIfPresent(Date.self, forKey: .pausedAt)
        pausedTotal = try c.decode(TimeInterval.self, forKey: .pausedTotal)
        idleSince = try c.decodeIfPresent(Date.self, forKey: .idleSince)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        updatedBy = try c.decode(String.self, forKey: .updatedBy)
        startedBy = try c.decodeIfPresent(String.self, forKey: .startedBy)
        lastActionAt = try c.decodeIfPresent(Date.self, forKey: .lastActionAt)
        pausedByIdle = try c.decode(.pausedByIdle, default: false)
    }

    /// A fresh timer waiting to start the first work block.
    public static func initial(settings: Settings, now: Date, deviceID: String) -> TimerState {
        TimerState(duration: settings.durations.duration(for: .work), updatedAt: now, updatedBy: deviceID)
    }

    /// When the phase will end if left running. `nil` if not started.
    public var endDate: Date? {
        guard let startedAt else { return nil }
        return startedAt + duration + pausedTotal
    }

    public func status(at now: Date) -> TimerStatus {
        guard let endDate else { return .notStarted }
        if pausedAt != nil { return .paused }
        return now < endDate ? .running : .overdue
    }

    /// Time left in the current phase, clamped to zero.
    public func remaining(at now: Date) -> TimeInterval {
        guard let endDate else { return duration }
        let reference = pausedAt ?? now
        return max(0, endDate.timeIntervalSince(reference))
    }

    /// Time actually spent in the phase so far (excludes pauses), capped at `duration`.
    public func elapsed(at now: Date) -> TimeInterval {
        duration - remaining(at: now)
    }
}
