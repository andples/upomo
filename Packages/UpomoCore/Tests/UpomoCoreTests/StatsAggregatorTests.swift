import Foundation
import Testing
@testable import UpomoCore

@Suite struct StatsAggregatorTests {
    let stats = StatsAggregator(calendar: utc)

    func work(_ start: Date, minutes active: Double = 25, completed: Bool = true) -> Session {
        Session(
            phase: .work,
            startedAt: start,
            endedAt: start.plus(minutes: active),
            plannedDuration: minutes(25),
            activeDuration: minutes(active),
            completed: completed,
            deviceID: "mac"
        )
    }

    func rest(_ start: Date) -> Session {
        Session(phase: .shortBreak, startedAt: start, endedAt: start.plus(minutes: 5), plannedDuration: 300, activeDuration: 300, completed: true, deviceID: "mac")
    }

    func day(_ n: Int, hour: Double = 0) -> Date {
        utc.startOfDay(for: t0) + Double(n) * 86_400 + hour * 3600
    }

    @Test func dailyCountsFocusAndBypasses() {
        let sessions = [
            work(day(0, hour: 9)),
            rest(day(0, hour: 9.5)),
            work(day(0, hour: 10), minutes: 10, completed: false),
            work(day(2, hour: 14)),
        ]
        let bypasses = [Bypass(at: day(0, hour: 9.2), minutes: 1, deviceID: "phone"),
                        Bypass(at: day(2, hour: 14.1), minutes: 1, deviceID: "phone"),
                        Bypass(at: day(9), minutes: 1, deviceID: "phone")]
        let daily = stats.daily(sessions: sessions, bypasses: bypasses, from: day(0), to: day(2, hour: 23))

        #expect(daily.map(\.day) == [day(0), day(1), day(2)])
        #expect(daily.map(\.pomodoros) == [1, 0, 1])
        #expect(daily.map(\.focus) == [minutes(35), 0, minutes(25)])
        #expect(daily.map(\.bypasses) == [1, 0, 1])
    }

    @Test func sessionsCountOnTheDayTheyStart() {
        let daily = stats.daily(sessions: [work(day(0, hour: 23.9))], from: day(0), to: day(1))
        #expect(daily.map(\.pomodoros) == [1, 0])
    }

    @Test func dayBoundariesFollowTheCalendarTimeZone() {
        var tokyo = utc
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let session = work(day(0, hour: 20)) // 05:00 next day in Tokyo
        let daily = StatsAggregator(calendar: tokyo).daily(sessions: [session], from: day(0, hour: 20), to: day(0, hour: 20))
        #expect(daily.count == 1)
        #expect(daily[0].pomodoros == 1)
        #expect(daily[0].day == day(0, hour: 15)) // midnight Tokyo = 15:00 UTC
    }

    @Test func weeklyFocus() {
        // t0 is Monday 2026-01-05; weeks start on Monday in `utc`.
        let sessions = [work(day(0, hour: 9)), work(day(6, hour: 9)), work(day(7, hour: 9), minutes: 5, completed: false)]
        let weekly = stats.weekly(sessions: sessions, from: day(0), to: day(13))
        #expect(weekly.map(\.weekStart) == [day(0), day(7)])
        #expect(weekly.map(\.pomodoros) == [2, 0])
        #expect(weekly.map(\.focus) == [minutes(50), minutes(5)])
    }

    @Test func streaks() {
        let sessions = [
            work(day(0, hour: 9)), work(day(1, hour: 9)), work(day(2, hour: 9)), // 3-day run
            work(day(5, hour: 9)), work(day(6, hour: 9)),                       // 2-day run
            work(day(4, hour: 9), completed: false),                            // not a pomodoro
            rest(day(3, hour: 9)),                                              // not work
        ]
        #expect(stats.streaks(sessions: sessions, today: day(6, hour: 12)) == Streaks(current: 2, longest: 3))
        // Today has nothing yet: the streak through yesterday still counts.
        #expect(stats.streaks(sessions: sessions, today: day(7, hour: 8)) == Streaks(current: 2, longest: 3))
        // A full missed day breaks it.
        #expect(stats.streaks(sessions: sessions, today: day(8, hour: 8)) == Streaks(current: 0, longest: 3))
        #expect(stats.streaks(sessions: [], today: day(0)) == Streaks(current: 0, longest: 0))
    }

    @Test func heatmapByWeekdayAndHour() {
        let sessions = [
            work(day(0, hour: 9)), work(day(0, hour: 9.5)), work(day(7, hour: 9.9)), // Mondays 09:xx
            work(day(1, hour: 14)),                                                 // Tuesday 14:00
            work(day(1, hour: 15), completed: false),                               // ignored
        ]
        let map = stats.heatmap(sessions: sessions)
        #expect(map.count(weekday: 2, hour: 9) == 3)
        #expect(map.count(weekday: 3, hour: 14) == 1)
        #expect(map.count(weekday: 3, hour: 15) == 0)
        #expect(map.maxCount == 3)
        #expect(map.counts.joined().reduce(0, +) == 4)
    }
}

@Suite struct StatsSummaryTests {
    let stats = StatsAggregator(calendar: utc)

    func work(_ start: Date, completed: Bool = true) -> Session {
        Session(phase: .work, startedAt: start, endedAt: start + 1500, plannedDuration: 1500, activeDuration: 1500, completed: completed, deviceID: "mac")
    }

    @Test func weekSummaryCoversSevenDaysEndingToday() {
        let today = t0.plus(minutes: 60 * 6) // Monday 15:00
        let sessions = [
            work(t0),                                // today
            work(t0 - 6 * 86_400),                   // first day of the range
            work(t0 - 7 * 86_400),                   // just outside: streaks only
            work(t0 + 86_400),                       // tomorrow: ignored
        ]
        let bypasses = [Bypass(at: t0, minutes: 1, deviceID: "phone")]
        let s = stats.summary(sessions: sessions, bypasses: bypasses, range: .week, today: today)

        #expect(s.daily.count == 7)
        #expect(s.from == utc.startOfDay(for: t0) - 6 * 86_400)
        #expect(s.totalPomodoros == 2)
        #expect(s.totalFocus == 3000)
        #expect(s.totalBypasses == 1)
        #expect(s.averageFocusPerDay == 3000.0 / 7)
        #expect(s.heatmap.counts.joined().reduce(0, +) == 2)
        #expect(s.streaks.current == 1)
        #expect(!s.isEmpty)
    }

    @Test func emptyHistory() {
        let s = stats.summary(sessions: [], bypasses: [], range: .quarter, today: t0)
        #expect(s.daily.count == 91)
        #expect(s.isEmpty)
        #expect(s.averageFocusPerDay == 0)
    }

    @Test func weekdaysStartOnTheCalendarsFirstDay() {
        #expect(stats.orderedWeekdays == [2, 3, 4, 5, 6, 7, 1])
        var sunday = utc
        sunday.firstWeekday = 1
        #expect(StatsAggregator(calendar: sunday).orderedWeekdays == [1, 2, 3, 4, 5, 6, 7])
    }
}
