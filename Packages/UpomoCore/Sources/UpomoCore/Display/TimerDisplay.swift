import Foundation

/// What to draw in the menu bar (or any compact indicator). Colours are hex strings; `nil` means the system label colour.
public struct IndicatorStyle: Equatable, Sendable {
    public var text: String
    public var phase: Phase
    /// Show a phase icon next to the text.
    public var showIcon: Bool
    public var color: String?
    /// Draw de-emphasised (paused).
    public var dimmed: Bool

    public init(text: String, phase: Phase, showIcon: Bool, color: String? = nil, dimmed: Bool = false) {
        self.text = text
        self.phase = phase
        self.showIcon = showIcon
        self.color = color
        self.dimmed = dimmed
    }
}

public struct NotificationText: Equatable, Sendable {
    public var title: String
    public var body: String
}

/// Formatting shared by the Mac menu bar, the iPhone app and notifications.
public enum TimerDisplay {
    public static func phaseName(_ phase: Phase) -> String {
        switch phase {
        case .work: "Focus"
        case .shortBreak: "Short break"
        case .longBreak: "Long break"
        }
    }

    /// A countdown clock. Rounds up, so a phase shows its full length at the start and `0:00` only at the end.
    /// With seconds: `25:00`, `4:05`, `1:02:03`. Without: `25m`, `1m`, `1h 5m`.
    public static func clock(_ seconds: TimeInterval, showSeconds: Bool) -> String {
        let seconds = max(0, seconds)
        if showSeconds {
            let total = Int((seconds - 1e-6).rounded(.up).clamped(min: 0))
            let h = total / 3600, m = total / 60 % 60, s = total % 60
            return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        }
        let minutes = Int((seconds / 60 - 1e-6).rounded(.up).clamped(min: 0))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// A total like `12h 30m` or `45m`, rounded to the nearest minute (for stats, not countdowns).
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// Time to show for the current phase. A phase that hasn't started shows its length from the current settings.
    public static func displayedRemaining(_ state: TimerState, settings: Settings, now: Date) -> TimeInterval {
        state.startedAt == nil ? settings.durations.duration(for: state.phase) : state.remaining(at: now)
    }

    /// Menu bar title for `state`. Callers should pass a state already advanced to `now`.
    public static func indicator(for state: TimerState, settings: Settings, now: Date) -> IndicatorStyle {
        let display = settings.display
        let clockText = clock(displayedRemaining(state, settings: settings, now: now), showSeconds: display.showSeconds)
        var style = IndicatorStyle(
            text: display.showCountdown ? clockText : "",
            phase: state.phase,
            showIcon: display.showPhaseIcon || !display.showCountdown
        )

        switch NudgePlanner(settings: settings).indicator(for: state, now: now) {
        case .idle:
            // Stopped: just the icon, unless icons are off (the item needs something to show).
            if style.showIcon { style.text = "" }
        case .running:
            break
        case .paused:
            style.dimmed = true
        case .ready(_, let highlight):
            if highlight { style.color = settings.phaseEnd.highlightColor }
        case .nudge(let color):
            style.color = color
        }
        return style
    }

    /// Banner text for a timeline event.
    public static func notification(for event: NudgeEvent, settings: Settings) -> NotificationText {
        switch event.trigger {
        case let .phaseEnd(ended, next):
            let title = ended == .work ? "Focus block done" : "\(phaseName(ended)) over"
            let minutes = clock(settings.durations.duration(for: next), showSeconds: false)
            let body = settings.autoStarts(next)
                ? "\(phaseName(next)) started (\(minutes))."
                : "Start your \(phaseName(next).lowercased()) (\(minutes)) when you're ready."
            return NotificationText(title: title, body: body)
        case .idle:
            return NotificationText(title: "Ready for the next block?", body: "Your timer is waiting for you to start.")
        }
    }
}

extension Comparable {
    func clamped(min lower: Self) -> Self { Swift.max(self, lower) }
}
