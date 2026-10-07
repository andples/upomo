import Foundation
import Testing
@testable import UpomoCore

@Suite struct NudgePlannerTests {
    let engine = makeEngine()
    let planner = NudgePlanner(settings: .default)

    var running: TimerState { engine.start(freshState(), now: t0).state }

    @Test func defaultTimelineAfterWorkBlock() {
        let events = planner.timeline(for: running, now: t0)
        #expect(events.map(\.date) == [t0.plus(minutes: 25), t0.plus(minutes: 30), t0.plus(minutes: 40)])

        let end = events[0]
        #expect(end.trigger == .phaseEnd(ended: .work, next: .shortBreak))
        #expect(end.banner == false)
        #expect(end.sound == .soft)
        #expect(end.haptic)

        #expect(events[1].trigger == .idle(stepIndex: 0))
        #expect(events[1].color == "#FFD60A")
        #expect(!events[1].banner)

        #expect(events[2].trigger == .idle(stepIndex: 1))
        #expect(events[2].banner)
        #expect(events[2].sound == .none)
    }

    @Test func onlyFutureEventsArePlanned() {
        let events = planner.timeline(for: running, now: t0.plus(minutes: 31))
        #expect(events.map(\.trigger) == [.idle(stepIndex: 1)])
    }

    @Test func pausedAndStoppedTimersPlanNothing() {
        let paused = engine.pause(running, now: t0.plus(minutes: 1)).state
        #expect(planner.timeline(for: paused, now: t0.plus(minutes: 1)).isEmpty)
        #expect(planner.timeline(for: freshState(), now: t0).isEmpty)
        let stopped = engine.stop(running, now: t0.plus(minutes: 1)).state
        #expect(planner.timeline(for: stopped, now: t0.plus(minutes: 1)).isEmpty)
    }

    @Test func disabledStepsAreSkipped() {
        var settings = Settings.default
        settings.idleNudge[0].enabled = false
        let events = NudgePlanner(settings: settings).timeline(for: running, now: t0)
        #expect(events.map(\.trigger) == [.phaseEnd(ended: .work, next: .shortBreak), .idle(stepIndex: 1)])
    }

    @Test func autoStartChainsPhaseEndsWithoutIdleNudges() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let planner = NudgePlanner(settings: settings, horizon: minutes(120))
        let events = planner.timeline(for: s, now: t0)
        #expect(events.allSatisfy { if case .phaseEnd = $0.trigger { true } else { false } })
        #expect(events.map(\.date) == [25, 30, 55, 60, 85, 90, 115].map { t0.plus(minutes: $0) })
        #expect(events[0].trigger == .phaseEnd(ended: .work, next: .shortBreak))
        #expect(events[1].trigger == .phaseEnd(ended: .shortBreak, next: .work))
    }

    @Test func autoStartBreakThenIdleBeforeWork() {
        var settings = Settings.default
        settings.autoStart.breaks = true
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let events = NudgePlanner(settings: settings).timeline(for: s, now: t0)
        #expect(events.map(\.date) == [25, 30, 35, 45].map { t0.plus(minutes: $0) })
    }

    @Test func repeatingBannerRepeatsAndIsCapped() {
        var settings = Settings.default
        settings.idleNudge = [.init(afterMin: 2, type: .banner, repeats: true, repeatEveryMin: 1, sound: true)]
        let planner = NudgePlanner(settings: settings, maxEvents: 10)
        let events = planner.timeline(for: running, now: t0)
        #expect(events.count == 10)
        #expect(events[1].date == t0.plus(minutes: 27))
        #expect(events[2].date == t0.plus(minutes: 28))
        #expect(events[1].sound == .standard)
    }

    @Test func repeatsLongInThePastDoNotStarveTheTimeline() {
        var settings = Settings.default
        settings.idleNudge = [.init(afterMin: 0, type: .banner, repeats: true, repeatEveryMin: 1)]
        settings.durations.resetAfterInactivity = false // this test waits 10 hours on purpose
        let idle = engine.advance(running, now: t0.plus(minutes: 25)).state
        let now = t0.plus(minutes: 25 + 600.5)
        let events = NudgePlanner(settings: settings, maxEvents: 5).timeline(for: idle, now: now)
        #expect(events.map(\.date) == [601, 602, 603, 604, 605].map { t0.plus(minutes: 25 + Double($0)) })
    }

    @Test func horizonLimitsTheTimeline() {
        let planner = NudgePlanner(settings: .default, horizon: minutes(28))
        #expect(planner.timeline(for: running, now: t0).count == 1)
    }

    @Test func verificationScenarioOneMinuteProfile() {
        // DESIGN.md: 1-min profile, idle colour at 30 s, then one banner.
        var settings = Settings.default
        settings.durations.workMin = 1
        settings.idleNudge = [
            .init(afterMin: 0.5, type: .color),
            .init(afterMin: 1, type: .banner),
        ]
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let events = NudgePlanner(settings: settings).timeline(for: s, now: t0)
        #expect(events.map(\.date) == [t0 + 60, t0 + 90, t0 + 120])
        #expect(events.filter(\.banner).count == 1)
    }

    @Test func indicatorFollowsTheTimer() {
        #expect(planner.indicator(for: freshState(), now: t0) == .idle)
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 1)) == .running(.work))
        let paused = engine.pause(running, now: t0.plus(minutes: 1)).state
        #expect(planner.indicator(for: paused, now: t0.plus(minutes: 2)) == .paused(.work))
        // Phase end before the yellow step: highlight per settings.
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 26)) == .ready(next: .shortBreak, highlight: true))
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 30)) == .nudge(color: "#FFD60A"))
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 90)) == .nudge(color: "#FFD60A"))
    }

    @Test func laterColorStepWins() {
        var settings = Settings.default
        settings.idleNudge = [
            .init(afterMin: 5, type: .color, color: "#FFD60A"),
            .init(afterMin: 10, type: .color, color: "#FF3B30"),
            .init(afterMin: 20, type: .color, color: "#000000", enabled: false),
        ].map { $0 }
        let planner = NudgePlanner(settings: settings)
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 31)) == .nudge(color: "#FFD60A"))
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 50)) == .nudge(color: "#FF3B30"))
    }

    @Test func phaseEndColorCanBeTurnedOff() {
        var settings = Settings.default
        settings.phaseEnd.color = false
        let planner = NudgePlanner(settings: settings)
        #expect(planner.indicator(for: running, now: t0.plus(minutes: 26)) == .ready(next: .shortBreak, highlight: false))
    }

    @Test func liveActivityStaleDate() {
        #expect(planner.colorNudgeDate(for: running, now: t0) == t0.plus(minutes: 30))
        let idle = engine.advance(running, now: t0.plus(minutes: 26)).state
        #expect(planner.colorNudgeDate(for: idle, now: t0.plus(minutes: 26)) == t0.plus(minutes: 30))
        #expect(planner.colorNudgeDate(for: freshState(), now: t0) == nil)
        let paused = engine.pause(running, now: t0.plus(minutes: 1)).state
        #expect(planner.colorNudgeDate(for: paused, now: t0.plus(minutes: 1)) == nil)

        var settings = Settings.default
        settings.autoStart.breaks = true
        let autoRunning = makeEngine(settings).start(freshState(settings), now: t0).state
        #expect(NudgePlanner(settings: settings).colorNudgeDate(for: autoRunning, now: t0) == nil)
    }
}

private extension Settings.IdleNudgeStep {
    init(afterMin: Double, type: Settings.NudgeType, color: String, enabled: Bool) {
        self.init(enabled: enabled, afterMin: afterMin, type: type, color: color)
    }
}
