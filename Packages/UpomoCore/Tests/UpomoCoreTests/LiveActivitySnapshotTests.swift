import Foundation
import Testing
@testable import UpomoCore

@Suite struct LiveActivitySnapshotTests {
    let engine = makeEngine()
    var running: TimerState { engine.start(freshState(), now: t0).state }

    /// The snapshot as the device that started the timer ("mac" in these tests) sees it.
    func snapshot(_ state: TimerState, _ settings: Settings = .default, at now: Date, on device: String = "mac") -> LiveActivitySnapshot? {
        LiveActivitySnapshot.make(for: state, settings: settings, deviceID: device, now: now)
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

    @Test func byDefaultOnlyTheStartingDeviceShowsIt() {
        // Started on the Mac: the iPhone shows nothing, so macOS has nothing to mirror back.
        #expect(snapshot(running, at: t0, on: "phone") == nil)
        #expect(snapshot(running, at: t0, on: "mac") != nil)

        var always = Settings.default
        always.display.liveActivity = .always
        #expect(snapshot(running, always, at: t0, on: "phone") != nil)

        var off = Settings.default
        off.display.liveActivity = .off
        #expect(snapshot(running, off, at: t0, on: "mac") == nil)
    }

    @Test func startedByCarriesThroughPhasesUntilAnotherDeviceStarts() {
        // Phone starts focus; the break that follows still belongs to the phone's run…
        let phone = makeEngine(device: "phone")
        var s = phone.start(freshState(), now: t0).state
        s = phone.advance(s, now: t0.plus(minutes: 26)).state
        #expect(s.startedBy == "phone")
        #expect(snapshot(s, at: t0.plus(minutes: 26), on: "phone")?.mode == .waiting)
        // …until the Mac starts the break: then the phone's activity goes away.
        s = makeEngine(device: "mac").start(s, now: t0.plus(minutes: 27)).state
        #expect(s.startedBy == "mac")
        #expect(snapshot(s, at: t0.plus(minutes: 28), on: "phone") == nil)
        // Stopping clears it.
        #expect(makeEngine().stop(s, now: t0.plus(minutes: 29)).state.startedBy == nil)
    }

    @Test func autoStartedPhasesKeepTheStarter() {
        var settings = Settings.default
        settings.autoStart = .init(breaks: true, work: true)
        let s = makeEngine(settings, device: "phone").start(freshState(settings), now: t0).state
        #expect(makeEngine(settings, device: "mac").advance(s, now: t0.plus(minutes: 40)).state.startedBy == "phone")
    }

    @Test func snapshotRoundTripsThroughJSON() throws {
        let s = try #require(snapshot(running, at: t0))
        #expect(try JSONDecoder().decode(LiveActivitySnapshot.self, from: JSONEncoder().encode(s)) == s)
    }
}
