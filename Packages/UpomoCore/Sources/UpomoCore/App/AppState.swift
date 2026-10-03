import Foundation

/// Everything one device holds: profiles, the live timer and history. Platform-independent; the
/// apps wrap it in an observable controller that persists it and schedules notifications.
public struct AppState: Equatable, Sendable {
    public private(set) var library: ProfileLibrary
    public private(set) var timer: TimerState
    public private(set) var sessions: [Session]
    public private(set) var bypasses: [Bypass]
    public let deviceID: String
    /// When `tick` last ran; events due after this and up to the next tick are reported once.
    public private(set) var lastTick: Date

    public init(
        library: ProfileLibrary = .makeDefault(),
        timer: TimerState? = nil,
        sessions: [Session] = [],
        bypasses: [Bypass] = [],
        deviceID: String,
        now: Date
    ) {
        self.library = library
        self.timer = timer ?? .initial(settings: library.active, now: now, deviceID: deviceID)
        self.sessions = sessions
        self.bypasses = bypasses
        self.deviceID = deviceID
        self.lastTick = now
    }

    public var settings: Settings { library.active }
    public var engine: TimerEngine { TimerEngine(settings: settings, deviceID: deviceID) }
    public var planner: NudgePlanner { NudgePlanner(settings: settings) }

    /// What changed in a mutation, so callers persist and reschedule only what's needed.
    public struct Changes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let timer = Changes(rawValue: 1 << 0)
        public static let history = Changes(rawValue: 1 << 1)
        public static let library = Changes(rawValue: 1 << 2)
    }

    // MARK: - Timer

    /// Catches the timer up to `now` and returns the timeline events that came due since the last tick,
    /// so the app can play in-app sounds and haptics for them.
    public mutating func tick(now: Date) -> (events: [NudgeEvent], changes: Changes) {
        guard now > lastTick else {
            lastTick = min(lastTick, now)
            return ([], [])
        }
        let due = planner.timeline(for: timer, now: lastTick).filter { $0.date <= now }
        lastTick = now
        return (due, apply(engine.advance(timer, now: now)))
    }

    @discardableResult
    public mutating func perform(_ action: TimerAction, now: Date) -> Changes {
        lastTick = max(lastTick, now)
        return apply(engine.perform(action, on: timer, now: now))
    }

    private mutating func apply(_ transition: TimerTransition) -> Changes {
        var changes: Changes = []
        if transition.state != timer {
            timer = transition.state
            changes.insert(.timer)
        }
        if !transition.sessions.isEmpty {
            sessions = Merge.sessions(sessions, transition.sessions)
            changes.insert(.history)
        }
        return changes
    }

    // MARK: - Profiles

    @discardableResult
    public mutating func updateLibrary(_ update: (inout ProfileLibrary) -> Void) -> Changes {
        var copy = library
        update(&copy)
        guard copy != library else { return [] }
        library = copy
        return .library
    }

    /// Edits the active profile.
    @discardableResult
    public mutating func updateSettings(_ update: (inout Settings) -> Void) -> Changes {
        updateLibrary { library in
            var settings = library.active
            update(&settings)
            library.active = settings
        }
    }

    /// Adds every imported profile (with fresh IDs) and activates the first one.
    @discardableResult
    public mutating func importProfiles(_ imported: SettingsImport) -> Changes {
        let profiles: [Settings] = switch imported {
        case .profile(let settings): [settings]
        case .library(let library): library.profiles.map(\.settings)
        }
        return updateLibrary { library in
            for (i, settings) in profiles.enumerated() {
                _ = library.add(settings, activate: i == 0)
            }
        }
    }

    // MARK: - History

    @discardableResult
    public mutating func logBypass(_ bypass: Bypass) -> Changes {
        bypasses = Merge.bypasses(bypasses, [bypass])
        return .history
    }
}
