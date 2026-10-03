import Foundation
import Testing
@testable import UpomoCore

@Suite struct TimerDisplayTests {
    @Test(arguments: [
        (1500.0, "25:00"), (1499.2, "25:00"), (1499.0, "24:59"), (245, "4:05"), (0.4, "0:01"), (0, "0:00"),
        (-3, "0:00"), (3723, "1:02:03"),
    ])
    func clockWithSeconds(seconds: Double, expected: String) {
        #expect(TimerDisplay.clock(seconds, showSeconds: true) == expected)
    }

    @Test(arguments: [(1500.0, "25m"), (1441, "25m"), (1440, "24m"), (30, "1m"), (0, "0m"), (3900, "1h 5m")])
    func clockWithoutSeconds(seconds: Double, expected: String) {
        #expect(TimerDisplay.clock(seconds, showSeconds: false) == expected)
    }

    @Test(arguments: [(0.0, "0m"), (29, "0m"), (31, "1m"), (2700, "45m"), (3600, "1h"), (45_000, "12h 30m"), (-5, "0m")])
    func durationTotals(seconds: Double, expected: String) {
        #expect(TimerDisplay.duration(seconds) == expected)
    }

    let engine = makeEngine()
    var running: TimerState { engine.start(freshState(), now: t0).state }

    /// Settings with the menu bar countdown on (it's off by default).
    static var countdown: Settings {
        var settings = Settings.default
        settings.display.showCountdown = true
        return settings
    }

    func style(_ state: TimerState, _ settings: Settings = countdown, at now: Date) -> IndicatorStyle {
        TimerDisplay.indicator(for: makeEngine(settings).advance(state, now: now).state, settings: settings, now: now)
    }

    @Test func runningShowsCountdown() {
        let s = style(running, at: t0.plus(minutes: 10))
        #expect(s == IndicatorStyle(text: "15:00", phase: .work, showIcon: true))
    }

    @Test func pausedIsDimmed() {
        let paused = engine.pause(running, now: t0.plus(minutes: 1)).state
        let s = style(paused, at: t0.plus(minutes: 5))
        #expect(s.text == "24:00")
        #expect(s.dimmed)
    }

    @Test func stoppedShowsJustTheIconUnlessIconsAreOff() {
        #expect(style(freshState(), at: t0).text == "")
        var settings = Self.countdown
        settings.display.showPhaseIcon = false
        #expect(style(freshState(), settings, at: t0).text == "25:00")
    }

    @Test func phaseEndHighlightsThenTurnsYellow() {
        let ready = style(running, at: t0.plus(minutes: 26))
        #expect(ready.phase == .shortBreak)
        #expect(ready.text == "5:00")
        #expect(ready.color == "#30D158")

        #expect(style(running, at: t0.plus(minutes: 30)).color == "#FFD60A")
    }

    @Test func notStartedPhaseShowsCurrentSettingsLength() {
        var settings = Self.countdown
        settings.durations.shortBreakMin = 7
        settings.display.showSeconds = false
        #expect(style(running, settings, at: t0.plus(minutes: 26)).text == "7m")
    }

    @Test func defaultIsIconOnlyButStillColoured() {
        let running = style(running, .default, at: t0.plus(minutes: 10))
        #expect(running == IndicatorStyle(text: "", phase: .work, showIcon: true))
        #expect(style(self.running, .default, at: t0.plus(minutes: 30)).color == "#FFD60A")

        var noIcon = Settings.default
        noIcon.display.showPhaseIcon = false
        #expect(style(self.running, noIcon, at: t0.plus(minutes: 10)).showIcon, "never an empty item")
    }

    @Test func notificationText() {
        let end = NudgeEvent(date: t0, trigger: .phaseEnd(ended: .work, next: .shortBreak), banner: true, sound: .soft, haptic: false)
        #expect(TimerDisplay.notification(for: end, settings: .default)
            == NotificationText(title: "Focus block done", body: "Start your short break (5m) when you're ready."))

        var auto = Settings.default
        auto.autoStart.work = true
        let breakEnd = NudgeEvent(date: t0, trigger: .phaseEnd(ended: .longBreak, next: .work), banner: true, sound: .soft, haptic: false)
        #expect(TimerDisplay.notification(for: breakEnd, settings: auto)
            == NotificationText(title: "Long break over", body: "Focus started (25m)."))

        let idle = NudgeEvent(date: t0, trigger: .idle(stepIndex: 1), banner: true, sound: .none, haptic: false)
        #expect(TimerDisplay.notification(for: idle, settings: .default).title == "Ready for the next block?")
    }
}
