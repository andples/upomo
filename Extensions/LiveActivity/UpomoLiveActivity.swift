import ActivityKit
import SwiftUI
import UpomoCore
import WidgetKit

@main
struct UpomoWidgetBundle: WidgetBundle {
    var body: some Widget {
        UpomoLiveActivity()
    }
}

/// Lock Screen banner and Dynamic Island for the running timer.
///
/// Nothing here runs on a schedule: the countdown is `Text(timerInterval:)` and the yellow idle
/// nudge appears when the system marks the activity stale (`staleDate` = phase end + nudge delay).
struct UpomoLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UpomoActivityAttributes.self) { context in
            LockScreenView(snapshot: context.state, isStale: context.isStale)
                .padding(16)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let s = context.state
            let tint = s.tint(isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(s.phaseName, systemImage: s.symbol)
                        .font(.headline)
                        .foregroundStyle(tint ?? .primary)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownText(snapshot: s)
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(tint ?? .primary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        Text(s.statusLine(isStale: context.isStale))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Dots(done: s.cycleIndex, total: s.cycleTotal)
                    }
                }
            } compactLeading: {
                Image(systemName: s.symbol)
                    .foregroundStyle(tint ?? .primary)
            } compactTrailing: {
                CountdownText(snapshot: s)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
                    .foregroundStyle(tint ?? .primary)
            } minimal: {
                Image(systemName: s.symbol)
                    .foregroundStyle(tint ?? .primary)
            }
            .keylineTint(tint)
        }
    }
}

private struct LockScreenView: View {
    let snapshot: LiveActivitySnapshot
    let isStale: Bool

    var body: some View {
        let tint = snapshot.tint(isStale: isStale)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(snapshot.phaseName, systemImage: snapshot.symbol)
                    .font(.headline)
                Spacer()
                CountdownText(snapshot: snapshot)
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .multilineTextAlignment(.trailing)
            }
            .foregroundStyle(tint ?? .primary)

            if snapshot.mode == .running, let start = snapshot.countdownStart, let end = snapshot.endDate {
                ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(tint ?? .accentColor)
            }

            HStack {
                Text(snapshot.statusLine(isStale: isStale))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Dots(done: snapshot.cycleIndex, total: snapshot.cycleTotal)
            }
        }
    }
}

private struct CountdownText: View {
    let snapshot: LiveActivitySnapshot

    var body: some View {
        if snapshot.mode == .running, let start = snapshot.countdownStart, let end = snapshot.endDate {
            Text(timerInterval: start...end, countsDown: true, showsHours: false)
        } else {
            Text(TimerDisplay.clock(snapshot.remaining, showSeconds: snapshot.showSeconds))
        }
    }
}

private struct Dots: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 6, height: 6)
            }
        }
    }
}

private extension LiveActivitySnapshot {
    var symbol: String { phase == .work ? "timer" : "cup.and.saucer" }

    /// Idle nudge colour once stale; phase-end highlight while waiting; otherwise none.
    func tint(isStale: Bool) -> Color? {
        if isStale, mode != .paused, let hex = nudgeColor { return Color(hex: hex) }
        if mode == .waiting, let hex = highlightColor { return Color(hex: hex) }
        return nil
    }

    func statusLine(isStale: Bool) -> String {
        switch mode {
        case .running: isStale ? "Phase ended — open upomo to start the next" : "In progress"
        case .paused: "Paused"
        case .waiting: "Up next — tap to start"
        }
    }
}
