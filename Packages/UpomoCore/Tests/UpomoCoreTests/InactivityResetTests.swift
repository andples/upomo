import Foundation
import Testing
@testable import UpomoCore

@Suite struct InactivityResetTests {
    /// Default settings: reset after 3 hours without touching the timer.
    let engine = makeEngine()

    /// Runs focus → break → focus → break with button presses, ending waiting for focus #3.
    func twoPomodoros() -> (state: TimerState, sessions: [Session], now: Date) {
        var s = freshState()
        var sessions: [Session] = []
        var now = t0
        for _ in 0..<4 {
            s = engine.start(s, now: now).state
            now = s.endDate!
            let t = engine.advance(s, now: now)
            s = t.state
            sessions += t.sessions
        }
        return (s, sessions, now)
    }

    @Test func sleepingResetsTheSetButKeepsFinishedPomodoros() {
        let (waiting, done, lastEnd) = twoPomodoros()
        #expect(done.filter(\.isPomodoro).count == 2)
        #expect(waiting.cycleIndex == 2)

        let morning = lastEnd.plus(minutes: 8 * 60)
        let t = engine.advance(waiting, now: morning)
        #expect(t.sessions.isEmpty, "nothing extra is recorded for a waiting timer")
        #expect(t.state.phase == .work)
        #expect(t.state.cycleIndex == 0)
        #expect(t.state.startedAt == nil)
        #expect(t.state.idleSince == nil, "no reminders after a reset")
        // Stamped at the moment of the reset, so both devices agree on sync.
        #expect(t.state.updatedAt == lastEnd.plus(minutes: 180))
    }

    @Test func noResetBeforeTheLimit() {
        let (waiting, _, lastEnd) = twoPomodoros()
        #expect(engine.advance(waiting, now: lastEnd.plus(minutes: 179)).state == waiting)
    }

    @Test func pausedAndForgottenBlockIsUnfinishedNotAPomodoro() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 10)).state
        let t = engine.advance(s, now: t0.plus(minutes: 10 + 600))
        #expect(t.sessions.count == 1)
        #expect(!t.sessions[0].isPomodoro)
        #expect(t.sessions[0].activeDuration == minutes(10), "the real focus minutes still count")
        #expect(t.sessions[0].endedAt == t0.plus(minutes: 190))
        #expect(t.state.cycleIndex == 0)
    }

    @Test func aBlockYouStartedIsNeverCutOff() {
        var settings = Settings.default
        settings.durations.workMin = 240
        settings.durations.resetAfterMin = 60
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let t = engine.advance(s, now: t0.plus(minutes: 200))
        #expect(t.state == s, "still running, 200 min into a 240 min block")
        let done = engine.advance(s, now: t0.plus(minutes: 241))
        #expect(done.sessions.first?.isPomodoro == true)
    }

    @Test func autoStartChainsStopAtTheLimit() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        settings.durations.resetAfterMin = 58
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        // work 0–25 ✓, break 25–30 ✓, work 30–55 ✓, break 55–60 cut at 58.
        let t = engine.advance(s, now: t0.plus(minutes: 8 * 60))
        #expect(t.sessions.map(\.phase) == [.work, .shortBreak, .work, .shortBreak])
        #expect(t.sessions.map(\.completed) == [true, true, true, false])
        #expect(t.sessions.filter(\.isPomodoro).count == 2)
        #expect(t.state.startedAt == nil)
        #expect(t.state.cycleIndex == 0)
    }

    @Test func aPhaseCutOffBeforeItRanIsNotRecorded() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        settings.durations.resetAfterMin = 60
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        // The break ends exactly at the limit (60): it counts; the focus block that would start then doesn't appear.
        let t = engine.advance(s, now: t0.plus(minutes: 8 * 60))
        #expect(t.sessions.map(\.completed) == [true, true, true, true])
    }

    @Test func touchingTheTimerPostponesTheReset() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        settings.durations.resetAfterMin = 60
        let engine = makeEngine(settings)
        var s = engine.start(freshState(settings), now: t0).state
        // Pause and resume at 50 min: the limit now counts from 50.
        s = engine.pause(s, now: t0.plus(minutes: 50)).state
        s = engine.resume(s, now: t0.plus(minutes: 50)).state
        let t = engine.advance(s, now: t0.plus(minutes: 100))
        #expect(t.state.startedAt != nil, "still running at 100: limit is 110")
    }

    @Test func canBeTurnedOff() {
        var settings = Settings.default
        settings.durations.resetAfterInactivity = false
        let engine = makeEngine(settings)
        let s = engine.advance(engine.start(freshState(settings), now: t0).state, now: t0.plus(minutes: 26)).state
        #expect(engine.advance(s, now: t0.plus(minutes: 26 + 24 * 60)).state == s)
    }

    @Test func noNudgesArePlannedPastTheReset() {
        var settings = Settings.default
        settings.durations.resetAfterMin = 10
        settings.idleNudge = [.init(afterMin: 5, type: .color), .init(afterMin: 15, type: .banner)]
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let planner = NudgePlanner(settings: settings)
        // Phase end at 25, colour at 30, reset at 35, banner at 40 is dropped.
        #expect(planner.timeline(for: s, now: t0).map(\.date) == [t0.plus(minutes: 25), t0.plus(minutes: 30)])
        #expect(planner.colorNudgeDate(for: s, now: t0) == t0.plus(minutes: 30))

        settings.durations.resetAfterMin = 5 // reset at 30 beats the colour at 30
        #expect(NudgePlanner(settings: settings).colorNudgeDate(for: s, now: t0) == nil)
        #expect(NudgePlanner(settings: settings).indicator(for: s, now: t0.plus(minutes: 31)) == .idle)
    }

    @Test func bothDevicesComputeTheSameReset() {
        let (waiting, _, lastEnd) = twoPomodoros()
        let later = lastEnd.plus(minutes: 600)
        let mac = makeEngine(device: "mac").advance(waiting, now: later).state
        let phone = makeEngine(device: "phone").advance(waiting, now: later.plus(minutes: 30)).state
        #expect(mac.updatedAt == phone.updatedAt)
        #expect(Merge.lww(mac, phone) == Merge.lww(phone, mac))
    }

    @Test func limitIsValidated() {
        var settings = Settings.default
        settings.durations.resetAfterMin = 5
        #expect(SettingsIO.validate(settings) == ["durations.resetAfterMin must be between 10 and 1440 minutes"])
    }
}
