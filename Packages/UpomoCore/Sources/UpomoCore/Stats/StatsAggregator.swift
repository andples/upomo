import Foundation

public struct DailyStat: Equatable, Sendable {
    /// Start of the day in the aggregator's calendar.
    public var day: Date
    public var pomodoros: Int
    /// Active time in work blocks, finished or not.
    public var focus: TimeInterval
    public var bypasses: Int
}

public struct WeeklyStat: Equatable, Sendable {
    /// Start of the week in the aggregator's calendar.
    public var weekStart: Date
    public var pomodoros: Int
    public var focus: TimeInterval
}

public struct Streaks: Equatable, Sendable {
    /// Consecutive days with at least one pomodoro, ending today (or yesterday if today has none yet).
    public var current: Int
    public var longest: Int
}

/// Pomodoros by weekday and hour of day (by block start).
public struct HourHeatmap: Equatable, Sendable {
    /// `counts[weekday - 1][hour]`, with `weekday` as in `Calendar` (1 = Sunday).
    public var counts: [[Int]]

    public init() {
        counts = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    }

    public func count(weekday: Int, hour: Int) -> Int { counts[weekday - 1][hour] }
    public var maxCount: Int { counts.joined().max() ?? 0 }
}

/// Aggregates history for the stats screens. All grouping uses the given calendar (and its time zone).
public struct StatsAggregator: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// One entry per day from `from` to `to` inclusive, zero-filled. Sessions count on the day they started.
    public func daily(sessions: [Session], bypasses: [Bypass] = [], from: Date, to: Date) -> [DailyStat] {
        let days = self.days(from: from, to: to)
        var stats = Dictionary(uniqueKeysWithValues: days.map { ($0, DailyStat(day: $0, pomodoros: 0, focus: 0, bypasses: 0)) })
        for session in sessions where session.phase == .work {
            let day = calendar.startOfDay(for: session.startedAt)
            guard stats[day] != nil else { continue }
            stats[day]!.focus += session.activeDuration
            if session.completed { stats[day]!.pomodoros += 1 }
        }
        for bypass in bypasses {
            let day = calendar.startOfDay(for: bypass.at)
            stats[day]?.bypasses += 1
        }
        return days.map { stats[$0]! }
    }

    /// One entry per week overlapping `from`...`to`, zero-filled.
    public func weekly(sessions: [Session], from: Date, to: Date) -> [WeeklyStat] {
        guard let first = weekStart(for: from), let last = weekStart(for: to), first <= last else { return [] }
        var weeks: [Date] = []
        var week = first
        while week <= last {
            weeks.append(week)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        var stats = Dictionary(uniqueKeysWithValues: weeks.map { ($0, WeeklyStat(weekStart: $0, pomodoros: 0, focus: 0)) })
        for session in sessions where session.phase == .work {
            guard let start = weekStart(for: session.startedAt), stats[start] != nil else { continue }
            stats[start]!.focus += session.activeDuration
            if session.completed { stats[start]!.pomodoros += 1 }
        }
        return weeks.map { stats[$0]! }
    }

    public func streaks(sessions: [Session], today: Date) -> Streaks {
        let activeDays = Set(sessions.filter(\.isPomodoro).map { calendar.startOfDay(for: $0.startedAt) })
        guard !activeDays.isEmpty else { return Streaks(current: 0, longest: 0) }

        var longest = 0
        for day in activeDays where !activeDays.contains(previousDay(day)) {
            var length = 1
            var next = nextDay(day)
            while activeDays.contains(next) {
                length += 1
                next = nextDay(next)
            }
            longest = max(longest, length)
        }

        let todayStart = calendar.startOfDay(for: today)
        var cursor = activeDays.contains(todayStart) ? todayStart : previousDay(todayStart)
        var current = 0
        while activeDays.contains(cursor) {
            current += 1
            cursor = previousDay(cursor)
        }
        return Streaks(current: current, longest: longest)
    }

    public func heatmap(sessions: [Session]) -> HourHeatmap {
        var map = HourHeatmap()
        for session in sessions where session.isPomodoro {
            let c = calendar.dateComponents([.weekday, .hour], from: session.startedAt)
            guard let weekday = c.weekday, let hour = c.hour else { continue }
            map.counts[weekday - 1][hour] += 1
        }
        return map
    }

    // MARK: - Helpers

    private func days(from: Date, to: Date) -> [Date] {
        var day = calendar.startOfDay(for: from)
        let last = calendar.startOfDay(for: to)
        var result: [Date] = []
        while day <= last {
            result.append(day)
            day = nextDay(day)
        }
        return result
    }

    private func nextDay(_ day: Date) -> Date {
        calendar.date(byAdding: .day, value: 1, to: day)!
    }

    private func previousDay(_ day: Date) -> Date {
        calendar.date(byAdding: .day, value: -1, to: day)!
    }

    private func weekStart(for date: Date) -> Date? {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start
    }
}

/// The time span shown on the stats screen, ending today.
public enum StatsRange: String, CaseIterable, Sendable, Identifiable {
    case week, month, quarter

    public var id: String { rawValue }
    public var days: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 91
        }
    }

    public var title: String {
        switch self {
        case .week: "7 days"
        case .month: "30 days"
        case .quarter: "3 months"
        }
    }
}

/// Everything the stats screen shows for one range.
public struct StatsSummary: Equatable, Sendable {
    public var range: StatsRange
    /// First day of the range (start of day).
    public var from: Date
    public var daily: [DailyStat]
    public var weekly: [WeeklyStat]
    /// Streaks count all history, not just the range.
    public var streaks: Streaks
    /// Pomodoros in the range by weekday and hour.
    public var heatmap: HourHeatmap

    public var totalPomodoros: Int { daily.reduce(0) { $0 + $1.pomodoros } }
    public var totalFocus: TimeInterval { daily.reduce(0) { $0 + $1.focus } }
    public var totalBypasses: Int { daily.reduce(0) { $0 + $1.bypasses } }
    public var averageFocusPerDay: TimeInterval { daily.isEmpty ? 0 : totalFocus / Double(daily.count) }
    public var isEmpty: Bool { totalFocus == 0 && totalBypasses == 0 }
}

extension StatsAggregator {
    public func summary(sessions: [Session], bypasses: [Bypass], range: StatsRange, today: Date) -> StatsSummary {
        let last = calendar.startOfDay(for: today)
        let from = calendar.date(byAdding: .day, value: -(range.days - 1), to: last)!
        let end = calendar.date(byAdding: .day, value: 1, to: last)!
        let inRange = sessions.filter { $0.startedAt >= from && $0.startedAt < end }
        return StatsSummary(
            range: range,
            from: from,
            daily: daily(sessions: inRange, bypasses: bypasses, from: from, to: last),
            weekly: weekly(sessions: inRange, from: from, to: last),
            streaks: streaks(sessions: sessions, today: today),
            heatmap: heatmap(sessions: inRange)
        )
    }

    /// Weekday numbers (1 = Sunday) in display order, starting at the calendar's first weekday.
    public var orderedWeekdays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }
}
