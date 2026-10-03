import Foundation
import Testing
@testable import UpomoCore

@Suite struct LiveActivitySnapshotTests {
    let engine = makeEngine()
    var running: TimerState { engine.start(freshState(), now: t0).state }

    func snapshot(_ state: TimerState, _ settings: Settings = .default, at now: Date) -> LiveActivitySnapshot? {
        LiveActivitySnapshot.make(for: state, settings: settings, now: now)
    }

    @Test func stoppedTimerHasNoActivity() {
        #expect(snapshot(freshState(), at: t0) == nil)
        let stopped = engine.stop(running, now: t0.plus(minutes: 3)).state
        #expect(snapshot(stopped, at: t0.plus(minutes: 3)) == nil)
    }

    @Test func runningCountsDownAndGoesStaleAtTheYellowNudge() throws {
        let s = try #require(snapshot(running, at: t0.plus(minutes: 1)))
        #expect(s.mode == .running)
        #expect(s.phase == .work)
        #expect(s.countdownStart == t0)
        #expect(s.endDate == t0.plus(minutes: 25))
        #expect(s.staleDate == t0.plus(minutes: 30))
        #expect(s.nudgeColor == "#FFD60A")
        #expect(s.cycleTotal == 4)
    }

    @Test func countdownIntervalFoldsInPauses() throws {
        var s = engine.pause(running, now: t0.plus(minutes: 5)).state
        s = engine.resume(s, now: t0.plus(minutes: 8)).state
        let snap = try #require(snapshot(s, at: t0.plus(minutes: 9)))
        #expect(snap.endDate == t0.plus(minutes: 28))
        #expect(snap.countdownStart == t0.plus(minutes: 3))
    }

    @Test func pausedIsFrozenAndNeverStale() throws {
        let paused = engine.pause(running, now: t0.plus(minutes: 10)).state
        let s = try #require(snapshot(paused, at: t0.plus(minutes: 60)))
        #expect(s.mode == .paused)
        #expect(s.remaining == minutes(15))
        #expect(s.endDate == nil)
        #expect(s.staleDate == nil)
    }

    @Test func waitingShowsNextPhaseWithHighlight() throws {
        let s = try #require(snapshot(running, at: t0.plus(minutes: 26)))
        #expect(s.mode == .waiting)
        #expect(s.phase == .shortBreak)
        #expect(s.remaining == minutes(5))
        #expect(s.cycleIndex == 1)
        #expect(s.highlightColor == "#30D158")
        #expect(s.staleDate == t0.plus(minutes: 30))
    }

    @Test func autoStartedNextPhaseIsNeverStale() throws {
        var settings = Settings.default
        settings.autoStart.breaks = true
        let s = try #require(snapshot(makeEngine(settings).start(freshState(settings), now: t0).state, settings, at: t0))
        #expect(s.staleDate == nil)
    }

    @Test func noColorStepsMeansNoStaleness() throws {
        var settings = Settings.default
        settings.idleNudge = [.init(afterMin: 15, type: .banner)]
        settings.phaseEnd.color = false
        let s = try #require(snapshot(running, settings, at: t0.plus(minutes: 26)))
        #expect(s.staleDate == nil)
        #expect(s.nudgeColor == nil)
        #expect(s.highlightColor == nil)
    }

    @Test func snapshotRoundTripsThroughJSON() throws {
        let s = try #require(snapshot(running, at: t0))
        #expect(try JSONDecoder().decode(LiveActivitySnapshot.self, from: JSONEncoder().encode(s)) == s)
    }
}
