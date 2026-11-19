import Foundation

/// One settings profile. Every user-facing behaviour lives here and round-trips through JSON.
///
/// Decoding is lenient: unknown keys are ignored and missing keys fall back to defaults.
/// Values that are present but malformed (wrong type, unknown enum case) fail decoding.
public struct Settings: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var name: String
    public var durations: Durations
    public var autoStart: AutoStart
    public var phaseEnd: PhaseEnd
    public var idleNudge: [IdleNudgeStep]
    public var gating: Gating
    public var display: Display
    public var shortcuts: Shortcuts
    public var controls: Controls
    public var idlePause: IdlePause

    public init(
        name: String = "Default",
        durations: Durations = Durations(),
        autoStart: AutoStart = AutoStart(),
        phaseEnd: PhaseEnd = PhaseEnd(),
        idleNudge: [IdleNudgeStep] = IdleNudgeStep.defaults,
        gating: Gating = Gating(),
        display: Display = Display(),
        shortcuts: Shortcuts = Shortcuts(),
        controls: Controls = Controls(),
        idlePause: IdlePause = IdlePause()
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.name = name
        self.durations = durations
        self.autoStart = autoStart
        self.phaseEnd = phaseEnd
        self.idleNudge = idleNudge
        self.gating = gating
        self.display = display
        self.shortcuts = shortcuts
        self.controls = controls
        self.idlePause = idlePause
    }

    public static let `default` = Settings()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings.default
        schemaVersion = try c.decode(.schemaVersion, default: Self.currentSchemaVersion)
        name = try c.decode(.name, default: d.name)
        durations = try c.decode(.durations, default: d.durations)
        autoStart = try c.decode(.autoStart, default: d.autoStart)
        phaseEnd = try c.decode(.phaseEnd, default: d.phaseEnd)
        idleNudge = try c.decode(.idleNudge, default: d.idleNudge)
        gating = try c.decode(.gating, default: d.gating)
        display = try c.decode(.display, default: d.display)
        shortcuts = try c.decode(.shortcuts, default: d.shortcuts)
        controls = try c.decode(.controls, default: d.controls)
        idlePause = try c.decode(.idlePause, default: d.idlePause)
    }

    /// Whether the given phase starts by itself when the previous one ends.
    public func autoStarts(_ phase: Phase) -> Bool {
        phase.isBreak ? autoStart.breaks : autoStart.work
    }

    // MARK: - Sections

    public struct Durations: Codable, Equatable, Sendable {
        public var workMin: Double
        public var shortBreakMin: Double
        public var longBreakMin: Double
        /// A long break replaces the short break after every N work blocks.
        public var longBreakEvery: Int
        public var longBreakEnabled: Bool
        /// Reset the set (back to the first focus block) after this long without touching the timer.
        /// Finished blocks stay in history; a block cut off by the reset isn't a pomodoro.
        public var resetAfterInactivity: Bool
        public var resetAfterMin: Double

        public init(
            workMin: Double = 25,
            shortBreakMin: Double = 5,
            longBreakMin: Double = 15,
            longBreakEvery: Int = 4,
            longBreakEnabled: Bool = true,
            resetAfterInactivity: Bool = true,
            resetAfterMin: Double = 180
        ) {
            self.workMin = workMin
            self.shortBreakMin = shortBreakMin
            self.longBreakMin = longBreakMin
            self.longBreakEvery = longBreakEvery
            self.longBreakEnabled = longBreakEnabled
            self.resetAfterInactivity = resetAfterInactivity
            self.resetAfterMin = resetAfterMin
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Durations()
            workMin = try c.decode(.workMin, default: d.workMin)
            shortBreakMin = try c.decode(.shortBreakMin, default: d.shortBreakMin)
            longBreakMin = try c.decode(.longBreakMin, default: d.longBreakMin)
            longBreakEvery = try c.decode(.longBreakEvery, default: d.longBreakEvery)
            longBreakEnabled = try c.decode(.longBreakEnabled, default: d.longBreakEnabled)
            resetAfterInactivity = try c.decode(.resetAfterInactivity, default: d.resetAfterInactivity)
            resetAfterMin = try c.decode(.resetAfterMin, default: d.resetAfterMin)
        }

        /// Length of a phase in seconds.
        public func duration(for phase: Phase) -> TimeInterval {
            switch phase {
            case .work: workMin * 60
            case .shortBreak: shortBreakMin * 60
            case .longBreak: longBreakMin * 60
            }
        }
    }

    public struct AutoStart: Codable, Equatable, Sendable {
        public var breaks: Bool
        public var work: Bool

        public init(breaks: Bool = false, work: Bool = false) {
            self.breaks = breaks
            self.work = work
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = AutoStart()
            breaks = try c.decode(.breaks, default: d.breaks)
            work = try c.decode(.work, default: d.work)
        }
    }

    public enum AlertSound: String, Codable, Sendable, CaseIterable {
        case none
        case soft
        case standard
    }

    /// What happens the moment a phase ends.
    public struct PhaseEnd: Codable, Equatable, Sendable {
        public static let defaultHighlightColor = "#30D158"

        /// Tint the indicator with `highlightColor` while the next phase waits to be started.
        public var color: Bool
        public var highlightColor: String
        public var sound: AlertSound
        public var haptic: Bool
        public var banner: Bool

        public init(
            color: Bool = true,
            highlightColor: String = PhaseEnd.defaultHighlightColor,
            sound: AlertSound = .soft,
            haptic: Bool = true,
            banner: Bool = false
        ) {
            self.color = color
            self.highlightColor = highlightColor
            self.sound = sound
            self.haptic = haptic
            self.banner = banner
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = PhaseEnd()
            color = try c.decode(.color, default: d.color)
            highlightColor = try c.decode(.highlightColor, default: d.highlightColor)
            sound = try c.decode(.sound, default: d.sound)
            haptic = try c.decode(.haptic, default: d.haptic)
            banner = try c.decode(.banner, default: d.banner)
        }
    }

    /// When the iPhone shows its Live Activity (Lock Screen and Dynamic Island).
    public enum LiveActivityMode: String, Codable, Sendable, CaseIterable {
        case always
        /// Only for timers started on that iPhone. macOS mirrors iPhone Live Activities into the
        /// menu bar with no way for apps to opt out, so this avoids a duplicate timer on the Mac
        /// when you start it there.
        case startedOnThisDevice
        case off
    }

    /// Where the Mac app takes its colours from.
    public enum Theme: String, Codable, Sendable, CaseIterable {
        /// Follow the utheme theme switcher live when it's installed; otherwise the system's colours.
        case utheme
        /// The system's colours (light or dark with macOS), ignoring utheme.
        case system
    }

    /// How the timer is shown in the Mac menu bar (and other compact places).
    public struct Display: Codable, Equatable, Sendable {
        /// Show the remaining time next to the icon. Off by default: just the icon, which still changes colour.
        public var showCountdown: Bool
        public var showSeconds: Bool
        /// Ignored (the icon is shown) when the countdown is off, so the item is never empty.
        public var showPhaseIcon: Bool
        /// iPhone Live Activity.
        public var liveActivity: LiveActivityMode
        /// Mac timer menu, settings and stats colours.
        public var theme: Theme

        public init(
            showCountdown: Bool = false,
            showSeconds: Bool = true,
            showPhaseIcon: Bool = true,
            liveActivity: LiveActivityMode = .startedOnThisDevice,
            theme: Theme = .utheme
        ) {
            self.showCountdown = showCountdown
            self.showSeconds = showSeconds
            self.showPhaseIcon = showPhaseIcon
            self.liveActivity = liveActivity
            self.theme = theme
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Display()
            showCountdown = try c.decode(.showCountdown, default: d.showCountdown)
            showSeconds = try c.decode(.showSeconds, default: d.showSeconds)
            showPhaseIcon = try c.decode(.showPhaseIcon, default: d.showPhaseIcon)
            liveActivity = try c.decode(.liveActivity, default: d.liveActivity)
            theme = try c.decode(.theme, default: d.theme)
        }
    }

    /// How the timer buttons behave.
    public struct Controls: Codable, Equatable, Sendable {
        /// Stop asks for a second click (or key press) before resetting. Not needed with hold-to-stop.
        public var confirmStop: Bool

        public init(confirmStop: Bool = true) {
            self.confirmStop = confirmStop
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            confirmStop = try c.decode(.confirmStop, default: Controls().confirmStop)
        }
    }

    /// Pausing the timer when you step away from the Mac (no keyboard or mouse input, or asleep).
    public struct IdlePause: Codable, Equatable, Sendable {
        public var enabled: Bool
        /// Minutes without input before the timer pauses. The pause is backdated to the last input.
        public var afterMin: Double
        /// Breaks keep running while you're away unless this is on.
        public var duringBreaks: Bool
        /// The first input after an automatic pause resumes the timer. Never resumes a pause you made.
        public var autoResume: Bool

        public init(enabled: Bool = true, afterMin: Double = 5, duringBreaks: Bool = false, autoResume: Bool = false) {
            self.enabled = enabled
            self.afterMin = afterMin
            self.duringBreaks = duringBreaks
            self.autoResume = autoResume
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = IdlePause()
            enabled = try c.decode(.enabled, default: d.enabled)
            afterMin = try c.decode(.afterMin, default: d.afterMin)
            duringBreaks = try c.decode(.duringBreaks, default: d.duringBreaks)
            autoResume = try c.decode(.autoResume, default: d.autoResume)
        }

        /// Whether a running phase pauses when you step away.
        public func applies(to phase: Phase) -> Bool {
            enabled && (!phase.isBreak || duringBreaks)
        }
    }

    /// Keyboard shortcuts as `KeyShortcut` text (`cmd+shift+p`); empty turns one off.
    public struct Shortcuts: Codable, Equatable, Sendable {
        /// System-wide: opens the timer menu from any app (Mac).
        public var openMenu: String
        /// The rest only work while the timer menu is open.
        public var startPause: String
        public var skip: String
        /// Not available while "hold to stop" friction is on.
        public var stop: String
        public var openSettings: String

        public init(
            openMenu: String = "opt+ctrl+p",
            startPause: String = "p",
            skip: String = "s",
            stop: String = "x",
            openSettings: String = "cmd+,"
        ) {
            self.openMenu = openMenu
            self.startPause = startPause
            self.skip = skip
            self.stop = stop
            self.openSettings = openSettings
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Shortcuts()
            openMenu = try c.decode(.openMenu, default: d.openMenu)
            startPause = try c.decode(.startPause, default: d.startPause)
            skip = try c.decode(.skip, default: d.skip)
            stop = try c.decode(.stop, default: d.stop)
            openSettings = try c.decode(.openSettings, default: d.openSettings)
        }

        /// The in-menu shortcuts, by name, for validation and display. They must all differ.
        public var inMenu: [(name: String, value: String)] {
            [("startPause", startPause), ("skip", skip), ("stop", stop), ("openSettings", openSettings)]
        }
    }

    public enum NudgeType: String, Codable, Sendable, CaseIterable {
        /// Tint the menu bar title / Live Activity.
        case color
        /// Post a notification banner.
        case banner
    }

    /// One step of the idle nudge: fires `afterMin` minutes after a phase ended with the next one not started.
    public struct IdleNudgeStep: Codable, Equatable, Sendable {
        public static let defaultColor = "#FFD60A"

        public var enabled: Bool
        public var afterMin: Double
        public var type: NudgeType
        /// Hex colour for `.color` steps.
        public var color: String
        /// Repeat the step every `repeatEveryMin` until the next phase starts (obtrusive; off by default).
        public var repeats: Bool
        public var repeatEveryMin: Double
        public var sound: Bool

        public init(
            enabled: Bool = true,
            afterMin: Double,
            type: NudgeType,
            color: String = IdleNudgeStep.defaultColor,
            repeats: Bool = false,
            repeatEveryMin: Double = 5,
            sound: Bool = false
        ) {
            self.enabled = enabled
            self.afterMin = afterMin
            self.type = type
            self.color = color
            self.repeats = repeats
            self.repeatEveryMin = repeatEveryMin
            self.sound = sound
        }

        public static let defaults: [IdleNudgeStep] = [
            IdleNudgeStep(afterMin: 5, type: .color),
            IdleNudgeStep(afterMin: 15, type: .banner),
        ]

        enum CodingKeys: String, CodingKey {
            case enabled, afterMin, type, color
            case repeats = "repeat"
            case repeatEveryMin, sound
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decode(.enabled, default: true)
            afterMin = try c.decode(.afterMin, default: 5)
            type = try c.decode(.type, default: .color)
            color = try c.decode(.color, default: Self.defaultColor)
            repeats = try c.decode(.repeats, default: false)
            repeatEveryMin = try c.decode(.repeatEveryMin, default: 5)
            sound = try c.decode(.sound, default: false)
        }
    }

    public enum GatingMode: String, Codable, Sendable, CaseIterable {
        /// Shield with "open for N min"; bypasses are logged.
        case nudge
        /// Shield with no bypass.
        case strict
        /// Strict, and stopping the timer requires holding the stop button.
        case strictHoldToStop
    }

    public enum BreakGating: String, Codable, Sendable, CaseIterable {
        case off
        case sameList
        case separateList
    }

    /// Phone gating options. Blocked-app selections are opaque device tokens and are not exported.
    public struct Gating: Codable, Equatable, Sendable {
        public var mode: GatingMode
        public var bypassMinutes: Double
        public var holdToStopSeconds: Double
        public var duringBreaks: BreakGating

        public init(
            mode: GatingMode = .nudge,
            bypassMinutes: Double = 1,
            holdToStopSeconds: Double = 5,
            duringBreaks: BreakGating = .off
        ) {
            self.mode = mode
            self.bypassMinutes = bypassMinutes
            self.holdToStopSeconds = holdToStopSeconds
            self.duringBreaks = duringBreaks
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Gating()
            mode = try c.decode(.mode, default: d.mode)
            bypassMinutes = try c.decode(.bypassMinutes, default: d.bypassMinutes)
            holdToStopSeconds = try c.decode(.holdToStopSeconds, default: d.holdToStopSeconds)
            duringBreaks = try c.decode(.duringBreaks, default: d.duringBreaks)
        }

        /// Whether stopping the timer needs a hold gesture.
        public var requiresHoldToStop: Bool { mode == .strictHoldToStop }
    }
}

extension KeyedDecodingContainer {
    /// Decodes `key`, or returns `fallback` when the key is missing or null.
    func decode<T: Decodable>(_ key: Key, default fallback: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback()
    }
}
