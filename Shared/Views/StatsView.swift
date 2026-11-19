import Charts
import SwiftUI
import UpomoCore

/// Pomodoros per day, focus time per day/week, gating bypasses, streaks and a time-of-day heatmap.
struct StatsView: View {
    let controller: TimerController
    @State private var range: StatsRange = .week

    private var summary: StatsSummary {
        StatsAggregator().summary(
            sessions: controller.app.sessions,
            bypasses: controller.app.bypasses,
            range: range,
            today: controller.now
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Range", selection: $range) {
                    ForEach(StatsRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                StatsContent(summary: summary)
            }
            .padding()
        }
    }
}

/// Tiles and charts for one summary (separate from the scroll view so it can be rendered offscreen).
struct StatsContent: View {
    let summary: StatsSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StatTiles(summary: summary)

            if summary.isEmpty {
                ContentUnavailableView(
                    "No sessions in this range",
                    systemImage: "chart.bar",
                    description: Text("Finish a focus block and it shows up here.")
                )
            } else {
                ChartCard(title: "Pomodoros per day") {
                    BarSeriesChart(
                        points: summary.daily.map { .init(date: $0.day, value: Double($0.pomodoros)) },
                        unit: .day,
                        measure: "Pomodoros",
                        axis: .count,
                        format: { "\(Int($0))" }
                    )
                }
                focusCard(summary)
                ChartCard(title: "Gating bypasses per day") {
                    if summary.totalBypasses == 0 {
                        Text("None in this range.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        BarSeriesChart(
                            points: summary.daily.map { .init(date: $0.day, value: Double($0.bypasses)) },
                            unit: .day,
                            measure: "Bypasses",
                            axis: .count,
                            height: 110,
                            format: { "\(Int($0))" }
                        )
                    }
                }
                ChartCard(title: "When you focus") {
                    FocusHeatmap(heatmap: summary.heatmap)
                }
            }
        }
    }

    /// Daily focus for short ranges; weekly for three months, where daily bars get too thin.
    @ViewBuilder private func focusCard(_ summary: StatsSummary) -> some View {
        if summary.range == .quarter {
            ChartCard(title: "Focus time per week") {
                BarSeriesChart(
                    points: summary.weekly.map { .init(date: $0.weekStart, value: $0.focus / 3600) },
                    unit: .weekOfYear,
                    measure: "Hours",
                    axis: .hours,
                    format: { TimerDisplay.duration($0 * 3600) }
                )
            }
        } else {
            ChartCard(title: "Focus time per day") {
                BarSeriesChart(
                    points: summary.daily.map { .init(date: $0.day, value: $0.focus / 3600) },
                    unit: .day,
                    measure: "Hours",
                    axis: .hours,
                    format: { TimerDisplay.duration($0 * 3600) }
                )
            }
        }
    }
}

// MARK: - Tiles

private struct StatTiles: View {
    let summary: StatsSummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(title: "Pomodoros", value: "\(summary.totalPomodoros)", detail: summary.range.title)
            StatTile(
                title: "Focus time",
                value: TimerDisplay.duration(summary.totalFocus),
                detail: "\(TimerDisplay.duration(summary.averageFocusPerDay)) a day on average"
            )
            StatTile(
                title: "Streak",
                value: days(summary.streaks.current),
                detail: "Best: \(days(summary.streaks.longest))"
            )
            StatTile(title: "Bypasses", value: "\(summary.totalBypasses)", detail: summary.range.title)
        }
    }

    private func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }
}

private struct StatTile: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

private struct ChartCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content
        }
    }
}

// MARK: - Colours

/// Reference dataviz palette: series blue stepped per mode, blue sequential ramp for magnitude.
/// In a utheme theme: the theme's accent, and a ramp from its background to its accent.
private enum ChartPalette {
    static func bar(_ scheme: ColorScheme, _ theme: ThemeColors?) -> Color {
        if let theme { return theme.accent }
        return Color(hex: scheme == .dark ? "#3987E5" : "#2A78D6")!
    }

    /// Sequential blue, from "near zero" (receding into the surface) to "most".
    static func ramp(_ scheme: ColorScheme, _ theme: ThemeColors?) -> [Color] {
        if let theme { return theme.ramp }
        let light = ["#CDE2FB", "#9EC5F4", "#6DA7EC", "#3987E5", "#256ABF", "#184F95", "#0D366B"]
        let dark = ["#104281", "#184F95", "#1C5CAB", "#2A78D6", "#5598E7", "#86B6EF", "#B7D3F6"]
        return (scheme == .dark ? dark : light).map { Color(hex: $0)! }
    }

    /// Empty heatmap cells: the palette's neutral gray.
    static func empty(_ scheme: ColorScheme, _ theme: ThemeColors?) -> Color {
        if let theme { return theme.empty }
        return Color(hex: scheme == .dark ? "#383835" : "#F0EFEC")!
    }
}

// MARK: - Bar chart

/// A single-series bar chart over days or weeks with a hover/tap tooltip.
private struct BarSeriesChart: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    let points: [Point]
    enum Axis { case count, hours }

    let unit: Calendar.Component
    let measure: String
    let axis: Axis
    var height: CGFloat = 180
    let format: (Double) -> String

    @State private var selection: Date?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.themeColors) private var theme

    private var selected: Point? {
        guard let selection else { return nil }
        return points.first { Calendar.current.isDate($0.date, equalTo: selection, toGranularity: unit) }
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
                BarMark(
                    x: .value("Date", point.date, unit: unit),
                    y: .value(measure, point.value),
                    width: .ratio(0.7)
                )
                .foregroundStyle(ChartPalette.bar(scheme, theme))
                .cornerRadius(4)
                .opacity(selected == nil || selected?.date == point.date ? 1 : 0.45)
                .accessibilityLabel(label(for: point.date))
                .accessibilityValue(format(point.value))
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date, unit: unit))
                    .foregroundStyle(.secondary.opacity(0.25))
                    .zIndex(-1)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: selected.date))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(format(selected.value))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.background, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                    }
            }
        }
        .chartXSelection(value: $selection)
        .chartYScale(domain: 0...yTicks.last!)
        .chartYAxis {
            AxisMarks(position: .leading, values: yTicks) { value in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(axis == .hours ? "\(Int(v))h" : "\(Int(v))")
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisValueLabel(format: unit == .weekOfYear ? .dateTime.month(.abbreviated).day() : .dateTime.weekday(.abbreviated).day())
            }
        }
        .frame(height: height)
    }

    /// Whole-number ticks (counts and hours), about four of them.
    private var yTicks: [Double] {
        let top = max(1, Int((points.map(\.value).max() ?? 0).rounded(.up)))
        let step = max(1, Int((Double(top) / 4).rounded(.up)))
        let last = Int((Double(top) / Double(step)).rounded(.up)) * step
        return stride(from: 0, through: last, by: step).map(Double.init)
    }

    private func label(for date: Date) -> String {
        unit == .weekOfYear
            ? "Week of \(date.formatted(.dateTime.month(.abbreviated).day()))"
            : date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

// MARK: - Heatmap

/// Pomodoros by weekday (rows) and hour (columns). A plain grid rather than a chart, so labels
/// and cells line up exactly; hover (Mac) or tap (iPhone) a cell for its value.
private struct FocusHeatmap: View {
    let heatmap: HourHeatmap

    @State private var selected: Cell?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.themeColors) private var theme

    private struct Cell: Equatable {
        let weekday: Int
        let hour: Int
    }

    private let weekdays = StatsAggregator().orderedWeekdays
    private var symbols: [String] { Calendar.current.shortWeekdaySymbols }

    var body: some View {
        let max = heatmap.maxCount
        VStack(alignment: .leading, spacing: 8) {
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                ForEach(weekdays, id: \.self) { weekday in
                    GridRow {
                        Text(symbols[weekday - 1])
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)
                        ForEach(0..<24, id: \.self) { hour in
                            cell(Cell(weekday: weekday, hour: hour), max: max)
                        }
                    }
                }
                GridRow {
                    Color.clear.frame(width: 32, height: 1)
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour % 3 == 0 ? String(format: "%02d", hour) : "")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            HStack {
                Text(selectionText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                legend(max: max)
            }
        }
    }

    private func cell(_ cell: Cell, max: Int) -> some View {
        let count = heatmap.count(weekday: cell.weekday, hour: cell.hour)
        return RoundedRectangle(cornerRadius: 2)
            .fill(color(count, max: max))
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if selected == cell {
                    RoundedRectangle(cornerRadius: 2).strokeBorder(.primary, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { selected = cell } else if selected == cell { selected = nil }
            }
            .onTapGesture { selected = selected == cell ? nil : cell }
            .accessibilityElement()
            .accessibilityLabel("\(symbols[cell.weekday - 1]) \(String(format: "%02d", cell.hour)):00")
            .accessibilityValue(count == 1 ? "1 pomodoro" : "\(count) pomodoros")
    }

    private var selectionText: String {
        guard let selected else { return "Hover or tap a cell" }
        let count = heatmap.count(weekday: selected.weekday, hour: selected.hour)
        let time = String(format: "%02d:00", selected.hour)
        return "\(symbols[selected.weekday - 1]) \(time) · \(count == 1 ? "1 pomodoro" : "\(count) pomodoros")"
    }

    private func color(_ count: Int, max: Int) -> Color {
        guard count > 0, max > 0 else { return ChartPalette.empty(scheme, theme) }
        let ramp = ChartPalette.ramp(scheme, theme)
        // Spread 1...max over the whole ramp; the lightest step is the smallest non-zero bucket.
        let step = Int((Double(count) / Double(max) * Double(ramp.count)).rounded(.up)) - 1
        return ramp[min(ramp.count - 1, Swift.max(0, step))]
    }

    private func legend(max: Int) -> some View {
        HStack(spacing: 4) {
            Text("0").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ChartPalette.empty(scheme, theme).frame(width: 10, height: 10).clipShape(RoundedRectangle(cornerRadius: 2))
                ForEach(Array(ChartPalette.ramp(scheme, theme).enumerated()), id: \.offset) { _, color in
                    color.frame(width: 10, height: 10).clipShape(RoundedRectangle(cornerRadius: 2))
                }
            }
            Text("\(max)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}
