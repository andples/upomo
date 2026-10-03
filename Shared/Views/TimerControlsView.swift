import SwiftUI
import UpomoCore

/// The timer: phase, countdown, cycle progress and Start/Pause/Skip/Stop.
struct TimerControlsView: View {
    let controller: TimerController

    private var timer: TimerState { controller.app.timer }
    private var settings: UpomoSettings { controller.settings }

    var body: some View {
        VStack(spacing: 12) {
            Text(TimerDisplay.phaseName(timer.phase))
                .font(.headline)
                .foregroundStyle(.secondary)

            Text(TimerDisplay.clock(controller.remaining, showSeconds: true))
                .font(.system(size: 44, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(clockColor)
                .contentTransition(.numericText(countsDown: true))

            CycleDots(done: timer.cycleIndex, total: max(1, settings.durations.longBreakEvery))

            HStack(spacing: 8) {
                primaryButton
                Button("Skip") { controller.perform(.skip) }
                stopButton
            }
            .controlSize(.large)
        }
    }

    private var clockColor: Color {
        let style = controller.indicator
        if let hex = style.color, let color = Color(hex: hex) { return color }
        return style.dimmed ? .secondary : .primary
    }

    @ViewBuilder private var primaryButton: some View {
        switch controller.status {
        case .running, .overdue:
            Button("Pause") { controller.perform(.pause) }
                .keyboardShortcut(.space, modifiers: [])
        case .paused:
            Button("Resume") { controller.perform(.resume) }
                .keyboardShortcut(.space, modifiers: [])
                .buttonStyle(.borderedProminent)
        case .notStarted:
            Button("Start") { controller.perform(.start) }
                .keyboardShortcut(.space, modifiers: [])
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
            Button("Stop") { controller.perform(.stop) }
                .disabled(isReset)
        }
    }
}

/// Filled dots for work blocks done in the current set.
struct CycleDots: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? Color.accentColor : Color.secondary.opacity(0.3))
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

    var body: some View {
        if seconds <= 0 {
            Button(title, action: action)
        } else {
            Text(title)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(alignment: .leading) {
                    GeometryReader { geometry in
                        Capsule().fill(Color.red.opacity(0.35))
                            .frame(width: geometry.size.width * progress)
                    }
                }
                .background(Capsule().fill(Color.secondary.opacity(0.15)))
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
