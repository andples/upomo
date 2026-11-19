import SwiftUI
import UpomoCore

/// The timer: phase, countdown, cycle progress and Start/Pause/Skip/Stop.
struct TimerControlsView: View {
    let controller: TimerController
    var clockSize: CGFloat = 44

    private var timer: TimerState { controller.app.timer }
    private var settings: UpomoSettings { controller.settings }
    private var shortcuts: UpomoSettings.Shortcuts { settings.shortcuts }

    /// Stop was pressed once and is waiting for confirmation.
    @State private var confirmingStop = false
    @Environment(\.themeColors) private var theme

    var body: some View {
        VStack(spacing: 12) {
            Text(TimerDisplay.phaseName(timer.phase))
                .font(.headline)
                .foregroundStyle(.secondary)

            Text(TimerDisplay.clock(controller.remaining, showSeconds: true))
                .font(.system(size: clockSize, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(clockColor)
                .contentTransition(.numericText(countsDown: true))

            CycleDots(done: timer.cycleIndex, total: max(1, settings.durations.longBreakEvery))

            if timer.pausedByIdle && controller.status == .paused {
                Text("Paused: you stepped away")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Group {
                if confirmingStop {
                    stopConfirmation
                } else {
                    HStack(spacing: 8) {
                        primaryButton
                        Button { controller.perform(.skip) } label: { ButtonLabel("Skip") }
                            .tabFocusable()
                            .settingsShortcut(shortcuts.skip, help: "Skip to the next phase")
                        stopButton
                    }
                }
            }
            .controlSize(.large)
        }
    }

    private var clockColor: Color {
        let style = controller.indicator
        if let hex = style.color {
            // In a theme, the default green and yellow become the theme's own.
            if let theme, hex.caseInsensitiveCompare(UpomoSettings.PhaseEnd.defaultHighlightColor) == .orderedSame {
                return theme.green
            }
            if let theme, hex.caseInsensitiveCompare(UpomoSettings.IdleNudgeStep.defaultColor) == .orderedSame {
                return theme.yellow
            }
            if let color = Color(hex: hex) { return color }
        }
        if let theme { return style.dimmed ? theme.muted : theme.foreground }
        return style.dimmed ? .secondary : .primary
    }

    @ViewBuilder private var primaryButton: some View {
        switch controller.status {
        case .running, .overdue:
            Button { controller.perform(.pause) } label: { ButtonLabel("Pause") }
                .tabFocusable()
                .settingsShortcut(shortcuts.startPause, help: "Pause")
        case .paused:
            Button { controller.perform(.resume) } label: { ButtonLabel("Resume") }
                .tabFocusable()
                .settingsShortcut(shortcuts.startPause, help: "Resume")
                .buttonStyle(.borderedProminent)
        case .notStarted:
            Button { controller.perform(.start) } label: { ButtonLabel("Start") }
                .tabFocusable()
                .settingsShortcut(shortcuts.startPause, help: "Start")
                .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder private var stopButton: some View {
        let isReset = timer.phase == .work && timer.cycleIndex == 0 && timer.startedAt == nil && timer.idleSince == nil
        if settings.gating.requiresHoldToStop && timer.startedAt != nil {
            HoldToConfirmButton(title: "Hold to stop", seconds: settings.gating.holdToStopSeconds) {
                controller.perform(.stop)
            }
        } else {
            // With hold-to-stop friction on, there's no stop key: a keypress would skip the friction.
            Button {
                if settings.controls.confirmStop { confirmingStop = true } else { controller.perform(.stop) }
            } label: {
                ButtonLabel("Stop")
            }
                .tabFocusable()
                .settingsShortcut(settings.gating.requiresHoldToStop ? "" : shortcuts.stop, help: "Stop and reset")
                .disabled(isReset)
        }
    }
}

extension TimerControlsView {
    /// Replaces the button row after a first Stop. The real Stop moves to the far left and Cancel
    /// takes Stop's old place, so a double-click lands on Cancel. Gives up after 5 seconds.
    fileprivate var stopConfirmation: some View {
        HStack(spacing: 8) {
            Button(role: .destructive) {
                confirmingStop = false
                controller.perform(.stop)
            } label: {
                ButtonLabel("Stop")
            }
            .tabFocusable()
            .buttonStyle(.borderedProminent)
            .tint(theme?.red ?? .red)
            .settingsShortcut(shortcuts.stop, help: "Stop and reset")

            Text("Reset this set?")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)

            Button { confirmingStop = false } label: { ButtonLabel("Cancel") }
                .tabFocusable()
                .keyboardShortcut(.cancelAction)
        }
        .task {
            try? await Task.sleep(for: .seconds(5))
            confirmingStop = false
        }
    }
}

/// A fixed-width button label, so the row doesn't shift when Start/Pause/Resume swap.
private struct ButtonLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).frame(minWidth: 64)
    }
}

/// Filled dots for work blocks done in the current set.
struct CycleDots: View {
    let done: Int
    let total: Int
    @Environment(\.themeColors) private var theme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? theme?.accent ?? .accentColor : (theme?.muted ?? .secondary).opacity(0.3))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(done) of \(total) focus blocks done")
    }
}

/// A button that only fires after being held for `seconds`, showing progress while held.
struct HoldToConfirmButton: View {
    let title: String
    let seconds: Double
    let action: () -> Void

    @State private var progress: CGFloat = 0
    @Environment(\.themeColors) private var theme

    var body: some View {
        if seconds <= 0 {
            Button(title, action: action)
                .tabFocusable()
        } else {
            Text(title)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(alignment: .leading) {
                    GeometryReader { geometry in
                        Capsule().fill((theme?.red ?? .red).opacity(0.35))
                            .frame(width: geometry.size.width * progress)
                    }
                }
                .background(Capsule().fill((theme?.muted ?? .secondary).opacity(0.15)))
                .contentShape(Capsule())
                .onLongPressGesture(minimumDuration: seconds, maximumDistance: 30) {
                    progress = 0
                    action()
                } onPressingChanged: { pressing in
                    withAnimation(pressing ? .linear(duration: seconds) : .easeOut(duration: 0.2)) {
                        progress = pressing ? 1 : 0
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Hold for \(Int(seconds)) seconds")
        }
    }
}
