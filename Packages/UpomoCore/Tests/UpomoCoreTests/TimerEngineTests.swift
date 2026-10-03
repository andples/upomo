import Foundation
import Testing
@testable import UpomoCore

@Suite struct TimerEngineTests {
    let engine = makeEngine()

    @Test func startRunsTheWorkPhase() {
        let t = engine.start(freshState(), now: t0)
        #expect(t.sessions.isEmpty)
        #expect(t.state.phase == .work)
        #expect(t.state.status(at: t0) == .running)
        #expect(t.state.endDate == t0.plus(minutes: 25))
        #expect(t.state.remaining(at: t0.plus(minutes: 10)) == minutes(15))
        #expect(t.state.updatedAt == t0)
        #expect(t.state.updatedBy == "mac")
    }

    @Test func pauseFreezesAndResumeShiftsTheEnd() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 10)).state
        #expect(s.status(at: t0.plus(minutes: 40)) == .paused)
        #expect(s.remaining(at: t0.plus(minutes: 40)) == minutes(15))

        s = engine.resume(s, now: t0.plus(minutes: 20)).state
        #expect(s.status(at: t0.plus(minutes: 20)) == .running)
        #expect(s.endDate == t0.plus(minutes: 35))
        #expect(s.remaining(at: t0.plus(minutes: 30)) == minutes(5))
        #expect(s.updatedAt == t0.plus(minutes: 20))
    }

    @Test func pausedPhaseDoesNotEnd() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 1)).state
        let t = engine.advance(s, now: t0.plus(minutes: 120))
        #expect(t.sessions.isEmpty)
        #expect(t.state == s)
    }

    @Test func phaseEndRecordsSessionAndWaitsForUser() {
        let s = engine.start(freshState(), now: t0).state
        let t = engine.advance(s, now: t0.plus(minutes: 30))

        #expect(t.sessions.count == 1)
        let session = t.sessions[0]
        #expect(session.phase == .work)
        #expect(session.completed)
        #expect(session.isPomodoro)
        #expect(session.activeDuration == minutes(25))
        #expect(session.endedAt == t0.plus(minutes: 25))
        #expect(session.id == Session.blockID(phase: .work, startedAt: t0))

        #expect(t.state.phase == .shortBreak)
        #expect(t.state.status(at: t0.plus(minutes: 30)) == .notStarted)
        #expect(t.state.idleSince == t0.plus(minutes: 25))
        #expect(t.state.cycleIndex == 1)
        // Stamped with the logical end time, not the time the device noticed.
        #expect(t.state.updatedAt == t0.plus(minutes: 25))
    }

    @Test func advanceBeforeTheEndDoesNothing() {
        let s = engine.start(freshState(), now: t0).state
        let t = engine.advance(s, now: t0.plus(minutes: 24))
        #expect(t.sessions.isEmpty)
        #expect(t.state == s)
    }

    @Test func longBreakAfterEveryFourthWorkBlock() {
        var s = freshState()
        var now = t0
        var phases: [Phase] = []
        for _ in 0..<9 {
            s = engine.start(s, now: now).state
            phases.append(s.phase)
            now = s.endDate!
            s = engine.advance(s, now: now).state
        }
        #expect(phases == [.work, .shortBreak, .work, .shortBreak, .work, .shortBreak, .work, .longBreak, .work])
        #expect(s.phase == .shortBreak)
        #expect(s.cycleIndex == 1)
    }

    @Test func longBreaksCanBeDisabled() {
        var settings = Settings.default
        settings.durations.longBreakEnabled = false
        settings.durations.longBreakEvery = 2
        let engine = makeEngine(settings)
        var s = freshState(settings)
        var now = t0
        var phases: [Phase] = []
        for _ in 0..<6 {
            s = engine.start(s, now: now).state
            phases.append(s.phase)
            now = s.endDate!
            s = engine.advance(s, now: now).state
        }
        #expect(!phases.contains(.longBreak))
        #expect(phases == [.work, .shortBreak, .work, .shortBreak, .work, .shortBreak])
    }

    @Test func autoStartCatchesUpAcrossSeveralPhases() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        // work 25, short 5, work 25 → ends at 55; at 58 we're 3 min into the second break.
        let t = engine.advance(s, now: t0.plus(minutes: 58))
        #expect(t.sessions.map(\.phase) == [.work, .shortBreak, .work])
        #expect(t.sessions.allSatisfy { $0.completed })
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.startedAt == t0.plus(minutes: 55))
        #expect(t.state.remaining(at: t0.plus(minutes: 58)) == minutes(2))
        #expect(t.state.status(at: t0.plus(minutes: 58)) == .running)
        #expect(t.state.idleSince == nil)
    }

    @Test func autoStartBreaksOnly() {
        var settings = Settings.default
        settings.autoStart.breaks = true
        let engine = makeEngine(settings)
        let s = engine.start(freshState(settings), now: t0).state
        let t = engine.advance(s, now: t0.plus(minutes: 40))
        #expect(t.sessions.map(\.phase) == [.work, .shortBreak])
        #expect(t.state.phase == .work)
        #expect(t.state.startedAt == nil)
        #expect(t.state.idleSince == t0.plus(minutes: 30))
    }

    @Test func skipRecordsIncompleteSessionAndAdvances() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 5)).state
        s = engine.resume(s, now: t0.plus(minutes: 8)).state
        let t = engine.skip(s, now: t0.plus(minutes: 10))
        #expect(t.sessions.count == 1)
        #expect(!t.sessions[0].completed)
        #expect(t.sessions[0].activeDuration == minutes(7))
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.idleSince == t0.plus(minutes: 10))
        #expect(t.state.updatedAt == t0.plus(minutes: 10))
    }

    @Test func skipUnstartedBreakRecordsNothing() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.advance(s, now: t0.plus(minutes: 25)).state
        let t = engine.skip(s, now: t0.plus(minutes: 26))
        #expect(t.sessions.isEmpty)
        #expect(t.state.phase == .work)
    }

    @Test func stopResetsToFreshSetWithoutIdleNudges() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.advance(engine.start(engine.advance(s, now: t0.plus(minutes: 25)).state, now: t0.plus(minutes: 25)).state,
                           now: t0.plus(minutes: 30)).state
        s = engine.start(s, now: t0.plus(minutes: 30)).state
        let t = engine.stop(s, now: t0.plus(minutes: 40))
        #expect(t.sessions.count == 1)
        #expect(t.sessions[0].activeDuration == minutes(10))
        #expect(!t.sessions[0].completed)
        #expect(t.state.phase == .work)
        #expect(t.state.cycleIndex == 0)
        #expect(t.state.startedAt == nil)
        #expect(t.state.idleSince == nil)
        #expect(t.state.updatedAt == t0.plus(minutes: 40))
    }

    @Test func stopWhilePausedCountsOnlyActiveTime() {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 3)).state
        let t = engine.stop(s, now: t0.plus(minutes: 20))
        #expect(t.sessions.first?.activeDuration == minutes(3))
    }

    @Test func actionsThatDoNotApplyLeaveStateUntouched() {
        let fresh = freshState()
        let later = t0.plus(minutes: 1)
        #expect(engine.pause(fresh, now: later).state == fresh)
        #expect(engine.resume(fresh, now: later).state == fresh)
        #expect(engine.stop(fresh, now: later).state == fresh)

        let running = engine.start(fresh, now: t0).state
        #expect(engine.start(running, now: later).state == running)
        #expect(engine.resume(running, now: later).state == running)
    }

    @Test func actionAfterMissedEndCatchesUpFirst() {
        let s = engine.start(freshState(), now: t0).state
        // The user presses pause long after the work block ended: the block is recorded, and
        // pause has nothing to pause because the break hasn't started.
        let t = engine.pause(s, now: t0.plus(minutes: 40))
        #expect(t.sessions.count == 1)
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.pausedAt == nil)
    }

    @Test func startUsesCurrentSettingsDuration() {
        var settings = Settings.default
        settings.durations.workMin = 50
        let s = makeEngine(settings).start(freshState(), now: t0).state
        #expect(s.duration == minutes(50))
    }

    @Test func performDispatchesActions() {
        let s = engine.perform(.start, on: freshState(), now: t0).state
        #expect(s.status(at: t0) == .running)
        #expect(engine.perform(.pause, on: s, now: t0.plus(minutes: 1)).state.status(at: t0.plus(minutes: 1)) == .paused)
    }

    @Test func zeroDurationDoesNotLoopForever() {
        var s = freshState()
        s.duration = 0
        s.startedAt = t0
        let t = engine.advance(s, now: t0.plus(minutes: 1))
        #expect(t.sessions.isEmpty)
    }

    @Test func blockIDIsStableAndDistinct() {
        #expect(Session.blockID(phase: .work, startedAt: t0) == Session.blockID(phase: .work, startedAt: t0))
        #expect(Session.blockID(phase: .work, startedAt: t0) != Session.blockID(phase: .shortBreak, startedAt: t0))
        #expect(Session.blockID(phase: .work, startedAt: t0) != Session.blockID(phase: .work, startedAt: t0 + 0.001))
        // 4096 ms apart differ only in the bits the UUID version nibble overwrites.
        #expect(Session.blockID(phase: .work, startedAt: t0) != Session.blockID(phase: .work, startedAt: t0 + 4.096))
    }

    @Test func timerStateRoundTripsThroughJSON() throws {
        var s = engine.start(freshState(), now: t0).state
        s = engine.pause(s, now: t0.plus(minutes: 2.5)).state
        let decoded = try JSONDecoder().decode(TimerState.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
    }
}
