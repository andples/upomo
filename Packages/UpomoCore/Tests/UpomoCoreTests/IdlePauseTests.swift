import Foundation
import Testing
@testable import UpomoCore

@Suite struct IdlePauseTests {
    /// Default settings: pause focus blocks after 5 min without input, breaks keep running, no auto-resume.
    let engine = makeEngine()

    func running(_ engine: TimerEngine? = nil, at date: Date = t0) -> TimerState {
        (engine ?? self.engine).start(freshState(), now: date).state
    }

    func settings(_ update: (inout Settings) -> Void) -> Settings {
        var settings = Settings.default
        update(&settings)
        return settings
    }

    @Test func pauseIsBackdatedToTheLastInput() {
        let s = running()
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15))
        #expect(t.sessions.isEmpty)
        #expect(t.state.pausedAt == t0.plus(minutes: 10))
        #expect(t.state.pausedByIdle)
        #expect(t.state.remaining(at: t0.plus(minutes: 15)) == minutes(15), "the time away isn't counted")
    }

    @Test func automaticPauseIsStampedNowAndIsNotAButtonPress() {
        let s = running()
        let now = t0.plus(minutes: 15)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: now)
        #expect(t.state.updatedAt == now, "sync is last-writer-wins, so the pause must not be backdated")
        #expect(t.state.updatedBy == "mac")
        #expect(t.state.lastActionAt == t0, "still the Start press")
    }

    @Test func noPauseBeforeTheThreshold() {
        let s = running()
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 14.9))
        #expect(t.state == s, "a no-op leaves updatedAt alone")
        #expect(t.sessions.isEmpty)
    }

    @Test func disabledNeverPauses() {
        let engine = makeEngine(settings { $0.idlePause.enabled = false })
        let s = running(engine)
        #expect(engine.idlePause(s, lastInputAt: t0.plus(minutes: 1), now: t0.plus(minutes: 20)).state == s)
    }

    @Test func thresholdIsConfigurable() {
        let engine = makeEngine(settings { $0.idlePause.afterMin = 10 })
        let s = running(engine)
        #expect(engine.idlePause(s, lastInputAt: t0.plus(minutes: 5), now: t0.plus(minutes: 14)).state == s)
        #expect(engine.idlePause(s, lastInputAt: t0.plus(minutes: 5), now: t0.plus(minutes: 15)).state.pausedAt == t0.plus(minutes: 5))
    }

    @Test func breaksArentPausedByDefault() {
        let engine = makeEngine(settings { $0.durations.shortBreakMin = 10 })
        var s = running(engine)
        s = engine.advance(s, now: t0.plus(minutes: 25)).state
        s = engine.start(s, now: t0.plus(minutes: 26)).state
        #expect(s.phase == .shortBreak)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 26), now: t0.plus(minutes: 32))
        #expect(t.state == s)
    }

    @Test func breaksPauseWithDuringBreaks() {
        let engine = makeEngine(settings {
            $0.durations.shortBreakMin = 10
            $0.idlePause.duringBreaks = true
        })
        var s = running(engine)
        s = engine.advance(s, now: t0.plus(minutes: 25)).state
        s = engine.start(s, now: t0.plus(minutes: 26)).state
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 26), now: t0.plus(minutes: 32))
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.pausedAt == t0.plus(minutes: 26))
        #expect(t.state.pausedByIdle)
    }

    @Test func waitingOrPausedTimersAreLeftAlone() {
        let waiting = freshState()
        #expect(engine.idlePause(waiting, lastInputAt: t0, now: t0.plus(minutes: 30)).state == waiting)
        let paused = engine.pause(running(), now: t0.plus(minutes: 5)).state
        let t = engine.idlePause(paused, lastInputAt: t0.plus(minutes: 1), now: t0.plus(minutes: 30))
        #expect(t.state == paused)
        #expect(!t.state.pausedByIdle)
    }

    @Test func neverEarlierThanTheLastButtonPressOnAnyDevice() {
        // Paused on the Mac, then resumed on the iPhone while the Mac sits idle.
        var s = engine.pause(running(), now: t0.plus(minutes: 5)).state
        s = makeEngine(device: "iphone").resume(s, now: t0.plus(minutes: 20)).state
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 5), now: t0.plus(minutes: 22))
        #expect(t.state == s, "less than 5 min since the resume")
        let later = engine.idlePause(s, lastInputAt: t0.plus(minutes: 5), now: t0.plus(minutes: 26))
        #expect(later.state.pausedAt == t0.plus(minutes: 20), "the iPhone resume isn't undone")
    }

    @Test func neverEarlierThanTheStartOfAnAutoStartedPhase() {
        let engine = makeEngine(settings {
            $0.autoStart = .init(breaks: true, work: true)
            $0.idlePause.duringBreaks = true
        })
        // Caught up already: the break started by itself at 25 min.
        let s = engine.advance(running(engine), now: t0.plus(minutes: 26)).state
        #expect(s.phase == .shortBreak)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 30))
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.pausedAt == t0.plus(minutes: 25))
    }

    @Test func phaseThatEndedBeforeYouLeftIsRecordedComplete() {
        // Left at 27 min: the focus block had already finished and the break waits to be started.
        let s = running()
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 27), now: t0.plus(minutes: 40))
        #expect(t.sessions.count == 1)
        #expect(t.sessions[0].isPomodoro)
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.startedAt == nil, "nothing running to pause")
        #expect(t.state.pausedAt == nil)
        #expect(t.state == engine.advance(s, now: t0.plus(minutes: 40)).state)
    }

    @Test func autoStartedPhaseAfterYouLeftIsPausedWhenYouLeft() {
        let engine = makeEngine(settings {
            $0.autoStart = .init(breaks: true, work: true)
            $0.idlePause.duringBreaks = true
        })
        // Focus 0–25 (completed), break 25–30 (completed), focus from 30; left at 33.
        let s = running(engine)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 33), now: t0.plus(minutes: 90))
        #expect(t.sessions.map(\.phase) == [.work, .shortBreak])
        #expect(t.sessions.allSatisfy { $0.completed })
        #expect(t.state.phase == .work)
        #expect(t.state.startedAt == t0.plus(minutes: 30))
        #expect(t.state.pausedAt == t0.plus(minutes: 33))
        #expect(t.state.remaining(at: t0.plus(minutes: 90)) == minutes(22))
    }

    @Test func autoStartedBreakAfterYouLeftKeepsRunningByDefault() {
        let engine = makeEngine(settings { $0.autoStart.breaks = true })
        // Left at 27 min, during the break that started by itself at 25.
        let s = running(engine)
        let now = t0.plus(minutes: 29)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 27), now: now)
        #expect(t.state == engine.advance(s, now: now).state)
        #expect(t.state.phase == .shortBreak)
        #expect(t.state.pausedAt == nil)
    }

    @Test func awayFromABreakPausesTheFocusBlockThatStartedByItself() {
        // Auto-start on for both: lid closed at 27 min, in the break (25–30); opened at 120.
        let auto = settings { $0.autoStart = .init(breaks: true, work: true) }
        let engine = makeEngine(auto)
        let s = engine.start(freshState(auto), now: t0).state
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 27), now: t0.plus(minutes: 120))
        #expect(t.sessions.filter(\.isPomodoro).count == 1, "only the block finished before you left")
        #expect(t.sessions.count == 2, "that block and the break")
        #expect(t.state.phase == .work)
        #expect(t.state.pausedAt == t0.plus(minutes: 30), "paused as the next focus block started")
        #expect(t.state.pausedByIdle)
        #expect(t.state.remaining(at: t0.plus(minutes: 120)) == minutes(25))
    }

    @Test func sleepingThroughTheBlockPausesItWhenTheLidClosed() {
        // Lid closed 10 min into the block; opened an hour later. The app calls idlePause on wake.
        let s = running()
        let wake = t0.plus(minutes: 70)
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: wake)
        #expect(t.sessions.isEmpty, "the block isn't counted as finished")
        #expect(t.state.phase == .work)
        #expect(t.state.pausedAt == t0.plus(minutes: 10))
        #expect(t.state.remaining(at: wake) == minutes(15))
    }

    @Test func pauseOlderThanTheResetLimitResetsTheSet() {
        // Lid closed 10 min in, opened the next morning.
        let s = running()
        let t = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 10 * 60))
        #expect(t.sessions.count == 1)
        #expect(!t.sessions[0].completed)
        #expect(t.sessions[0].activeDuration == minutes(10))
        #expect(t.sessions[0].endedAt == t0.plus(minutes: 190), "reset 3 h after the backdated pause")
        #expect(t.state.startedAt == nil)
        #expect(t.state.cycleIndex == 0)
        #expect(!t.state.pausedByIdle)
    }

    @Test func idleResumeOnlyResumesAutomaticPausesWithAutoResume() {
        let auto = makeEngine(settings { $0.idlePause.autoResume = true })
        let s = running(auto)
        let idlePaused = auto.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15)).state

        // Auto-resume off (the default): stays paused.
        #expect(engine.idleResume(idlePaused, now: t0.plus(minutes: 20)).state == idlePaused)

        let resumed = auto.idleResume(idlePaused, now: t0.plus(minutes: 20)).state
        #expect(resumed.pausedAt == nil)
        #expect(!resumed.pausedByIdle)
        #expect(resumed.lastActionAt == t0.plus(minutes: 20))
        #expect(resumed.remaining(at: t0.plus(minutes: 20)) == minutes(15))

        // A pause you made is never resumed for you.
        let manual = auto.pause(s, now: t0.plus(minutes: 10)).state
        #expect(auto.idleResume(manual, now: t0.plus(minutes: 20)).state == manual)
        // Nor is a running timer touched.
        #expect(auto.idleResume(s, now: t0.plus(minutes: 5)).state == s)
    }

    @Test func buttonsClearTheAutomaticFlag() {
        let s = running()
        let idlePaused = engine.idlePause(s, lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15)).state
        #expect(idlePaused.pausedByIdle)
        let now = t0.plus(minutes: 16)
        let resumed = engine.resume(idlePaused, now: now).state
        #expect(!resumed.pausedByIdle)
        #expect(!engine.pause(resumed, now: now.plus(minutes: 1)).state.pausedByIdle)
        #expect(!engine.skip(idlePaused, now: now).state.pausedByIdle)
        #expect(!engine.stop(idlePaused, now: now).state.pausedByIdle)
    }

    @Test func plannerTreatsItLikeAnyPause() {
        let s = engine.idlePause(running(), lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15)).state
        let planner = NudgePlanner(settings: .default)
        #expect(planner.timeline(for: s, now: t0.plus(minutes: 15)).isEmpty, "no phase-end reminder while paused")
        #expect(planner.indicator(for: s, now: t0.plus(minutes: 15)) == .paused(.work))
    }

    @Test func appStateAppliesIdlePauseAndResume() {
        var settings = Settings.default
        settings.idlePause.autoResume = true
        var library = ProfileLibrary.makeDefault()
        library.active = settings
        var app = AppState(library: library, deviceID: "mac", now: t0)
        app.perform(.start, now: t0)
        #expect(app.idlePause(lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 12)).isEmpty)
        #expect(app.idlePause(lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15)) == .timer)
        #expect(app.timer.pausedByIdle)
        #expect(app.idleResume(now: t0.plus(minutes: 20)) == .timer)
        #expect(app.timer.pausedAt == nil)
    }

    // MARK: - Persistence and sync

    @Test func flagSurvivesEncoding() throws {
        let s = engine.idlePause(running(), lastInputAt: t0.plus(minutes: 10), now: t0.plus(minutes: 15)).state
        let decoded = try JSONDecoder().decode(TimerState.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
    }

    @Test func stateWrittenBeforeTheFlagStillDecodes() throws {
        // A paused state as written by an older version (no pausedByIdle, no lastActionAt).
        let s = engine.pause(running(), now: t0.plus(minutes: 5)).state
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        object["pausedByIdle"] = nil
        object["lastActionAt"] = nil
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TimerState.self, from: data)
        #expect(!decoded.pausedByIdle)
        #expect(decoded.pausedAt == s.pausedAt)

        // And inside a sync message.
        var message = try JSONSerialization.jsonObject(
            with: SyncMessage(senderID: "old", sentAt: t0, snapshot: SyncSnapshot(state: s)).encoded()) as! [String: Any]
        var snapshot = message["snapshot"] as! [String: Any]
        snapshot["state"] = object
        message["snapshot"] = snapshot
        let received = try SyncMessage.decode(JSONSerialization.data(withJSONObject: message))
        #expect(received.snapshot.state?.pausedByIdle == false)
    }

    // MARK: - Settings

    @Test func settingsDefaults() {
        let idle = Settings.default.idlePause
        #expect(idle == .init(enabled: true, afterMin: 5, duringBreaks: false, autoResume: false))
    }

    @Test func settingsRoundTripAndOldFiles() throws {
        var custom = Settings.default
        custom.idlePause = .init(enabled: false, afterMin: 12, duringBreaks: true, autoResume: true)
        let data = try SettingsIO.export(custom)
        #expect(String(decoding: data, as: UTF8.self).contains("\"idlePause\""))
        #expect(try SettingsIO.importSettings(data) == custom)

        let old = try SettingsIO.importSettings(Data(#"{ "durations": { "workMin": 45 } }"#.utf8))
        #expect(old.idlePause == Settings.default.idlePause)
        let partial = try SettingsIO.importSettings(Data(#"{ "idlePause": { "autoResume": true } }"#.utf8))
        #expect(partial.idlePause == .init(autoResume: true))
    }

    @Test(arguments: [0.0, -1, 0.5, 121])
    func settingsRejectBadThresholds(afterMin: Double) {
        var settings = Settings.default
        settings.idlePause.afterMin = afterMin
        #expect(SettingsIO.validate(settings) == ["idlePause.afterMin must be between 1 and 120 minutes"])
    }

    @Test(arguments: [
        ("afk", "idlePause.enabled"),
        ("step away", "idlePause.enabled"),
        ("auto pause", "idlePause.enabled"),
        ("idle", "idlePause.enabled"),
        ("auto resume", "idlePause.autoResume"),
        ("pause breaks", "idlePause.duringBreaks"),
    ])
    func searchFindsIt(query: String, expected: String) {
        #expect(SettingsSearch.search(query, platform: .mac).first?.id == expected,
                "\(SettingsSearch.search(query, platform: .mac).map(\.id))")
    }

    @Test func searchExplainsItOnTheMacOnly() {
        for id in ["idlePause.enabled", "idlePause.duringBreaks", "idlePause.autoResume"] {
            #expect(SettingsSearch.item(id)?.help?.isEmpty == false, "\(id) needs an explanation")
        }
        #expect(SettingsSearch.search("afk", platform: .iPhone).allSatisfy { !$0.id.hasPrefix("idlePause") })
    }
}
