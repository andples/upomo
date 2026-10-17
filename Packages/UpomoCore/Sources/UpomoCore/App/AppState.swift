import Foundation

/// Everything one device holds: profiles, the live timer and history. Platform-independent; the
/// apps wrap it in an observable controller that persists it and schedules notifications.
public struct AppState: Equatable, Sendable {
    public private(set) var library: ProfileLibrary
    public private(set) var timer: TimerState
    public private(set) var sessions: [Session]
    public private(set) var bypasses: [Bypass]
    /// When the active profile or its settings last changed, for last-writer-wins sync.
    public private(set) var settingsStamp: SyncStamp
    public let deviceID: String
    /// When `tick` last ran; events due after this and up to the next tick are reported once.
    public private(set) var lastTick: Date

    public init(
        library: ProfileLibrary = .makeDefault(),
        timer: TimerState? = nil,
        sessions: [Session] = [],
        bypasses: [Bypass] = [],
        settingsStamp: SyncStamp? = nil,
        deviceID: String,
        now: Date
    ) {
        self.library = library
        // A default timer is stamped in the distant past by no one, so it never overrides a real
        // one on sync and two untouched devices agree without swapping defaults.
        self.timer = timer ?? .initial(settings: library.active, now: .distantPast, deviceID: "")
        self.sessions = sessions
        self.bypasses = bypasses
        // Never-edited settings lose to any edit made on another device.
        self.settingsStamp = settingsStamp ?? SyncStamp(updatedAt: .distantPast, updatedBy: deviceID)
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

    /// Pauses if you've stepped away (see `TimerEngine.idlePause`). Call it periodically right after
    /// `tick` with the time of the last keyboard or mouse input, and on wake with the time the Mac
    /// went to sleep *before* `tick`, so a block you slept through isn't counted as finished. Like a
    /// button press, events that came due before `now` aren't reported by the next `tick`.
    @discardableResult
    public mutating func idlePause(lastInputAt: Date?, now: Date) -> Changes {
        lastTick = max(lastTick, now)
        return apply(engine.idlePause(timer, lastInputAt: lastInputAt, now: now))
    }

    /// Resumes an automatic pause on the first input after it (see `TimerEngine.idleResume`).
    @discardableResult
    public mutating func idleResume(now: Date) -> Changes {
        lastTick = max(lastTick, now)
        return apply(engine.idleResume(timer, now: now))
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

    /// Edits profiles. Changing the active profile or its settings stamps them for sync.
    @discardableResult
    public mutating func updateLibrary(now: Date = Date(), _ update: (inout ProfileLibrary) -> Void) -> Changes {
        var copy = library
        update(&copy)
        guard copy != library else { return [] }
        if copy.activeID != library.activeID || copy.active != library.active {
            settingsStamp = SyncStamp(updatedAt: now, updatedBy: deviceID)
        }
        library = copy
        return .library
    }

    /// Edits the active profile.
    @discardableResult
    public mutating func updateSettings(now: Date = Date(), _ update: (inout Settings) -> Void) -> Changes {
        updateLibrary(now: now) { library in
            var settings = library.active
            update(&settings)
            library.active = settings
        }
    }

    /// Adds every imported profile (with fresh IDs) and activates the first one.
    @discardableResult
    public mutating func importProfiles(_ imported: SettingsImport, now: Date = Date()) -> Changes {
        let profiles: [Settings] = switch imported {
        case .profile(let settings): [settings]
        case .library(let library): library.profiles.map(\.settings)
        }
        return updateLibrary(now: now) { library in
            for (i, settings) in profiles.enumerated() {
                _ = library.add(settings, activate: i == 0)
            }
        }
    }

    // MARK: - Sync

    public var syncedSettings: SyncedSettings {
        SyncedSettings(profileID: library.activeID, settings: settings, updatedAt: settingsStamp.updatedAt, updatedBy: settingsStamp.updatedBy)
    }

    /// What to send to other devices. History is limited to sessions that ended at or after
    /// `sessionsSince` (pass `nil` for everything, e.g. when a peer first connects).
    public func syncSnapshot(sessionsSince: Date? = nil) -> SyncSnapshot {
        SyncSnapshot(
            state: timer,
            settings: syncedSettings,
            sessions: sessionsSince.map { since in sessions.filter { $0.endedAt >= since } } ?? sessions,
            bypasses: sessionsSince.map { since in bypasses.filter { $0.at >= since } } ?? bypasses
        )
    }

    /// Merges what another device sent: the most recent timer action and settings edit win, and
    /// history is combined.
    @discardableResult
    public mutating func merge(_ remote: SyncSnapshot) -> Changes {
        var changes: Changes = []
        if let state = remote.state {
            let merged = Merge.lww(timer, state)
            if merged != timer {
                timer = merged
                changes.insert(.timer)
            }
        }
        let mergedSessions = Merge.sessions(sessions, remote.sessions)
        let mergedBypasses = Merge.bypasses(bypasses, remote.bypasses)
        if mergedSessions != sessions || mergedBypasses != bypasses {
            sessions = mergedSessions
            bypasses = mergedBypasses
            changes.insert(.history)
        }
        if let incoming = remote.settings, Merge.lww(syncedSettings, incoming) == incoming, incoming != syncedSettings {
            var copy = library
            copy.upsert(Profile(id: incoming.profileID, settings: incoming.settings))
            settingsStamp = SyncStamp(updatedAt: incoming.updatedAt, updatedBy: incoming.updatedBy)
            if copy != library { library = copy }
            changes.insert(.library)
        }
        return changes
    }

    // MARK: - History

    @discardableResult
    public mutating func logBypass(_ bypass: Bypass) -> Changes {
        bypasses = Merge.bypasses(bypasses, [bypass])
        return .history
    }
}
