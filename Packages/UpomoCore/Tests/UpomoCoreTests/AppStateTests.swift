import Foundation
import Testing
@testable import UpomoCore

@Suite struct AppStateTests {
    @Test func performAndTickRecordHistory() {
        var app = AppState(deviceID: "mac", now: t0)
        #expect(app.perform(.start, now: t0) == .timer)
        #expect(app.perform(.start, now: t0) == [], "starting twice changes nothing")

        let (events, changes) = app.tick(now: t0.plus(minutes: 26))
        #expect(changes == [.timer, .history])
        #expect(app.sessions.count == 1)
        #expect(app.timer.phase == .shortBreak)
        #expect(events.map(\.trigger) == [.phaseEnd(ended: .work, next: .shortBreak)])
    }

    @Test func eachEventIsReportedOnce() {
        var app = AppState(deviceID: "mac", now: t0)
        app.perform(.start, now: t0)
        var fired: [NudgeEvent.Trigger] = []
        var now = t0
        while now < t0.plus(minutes: 45) {
            now += 1
            fired += app.tick(now: now).events.map(\.trigger)
        }
        #expect(fired == [.phaseEnd(ended: .work, next: .shortBreak), .idle(stepIndex: 0), .idle(stepIndex: 1)])
    }

    @Test func tickCatchesUpAfterSleep() {
        var app = AppState(deviceID: "mac", now: t0)
        app.perform(.start, now: t0)
        let (events, _) = app.tick(now: t0.plus(minutes: 50))
        #expect(events.count == 3)
    }

    @Test func clockGoingBackwardsDoesNothing() {
        var app = AppState(deviceID: "mac", now: t0)
        app.perform(.start, now: t0)
        let before = app
        let (events, changes) = app.tick(now: t0 - 10)
        #expect(events.isEmpty)
        #expect(changes.isEmpty)
        #expect(app.timer == before.timer)
    }

    @Test func settingsEditsApplyToTheNextPhase() {
        var app = AppState(deviceID: "mac", now: t0)
        #expect(app.updateSettings { $0.durations.workMin = 1 } == .library)
        #expect(app.updateSettings { $0.durations.workMin = 1 } == [], "no-op edits report no change")
        app.perform(.start, now: t0)
        #expect(app.timer.duration == 60)
    }

    @Test func importAddsAndActivatesProfiles() throws {
        var app = AppState(deviceID: "mac", now: t0)
        var test = Settings.default
        test.name = "Test"
        app.importProfiles(.profile(test))
        #expect(app.library.profiles.count == 2)
        #expect(app.settings.name == "Test")

        var library = ProfileLibrary.makeDefault()
        library.add(test)
        app.importProfiles(.library(library))
        #expect(app.library.profiles.count == 4)
        #expect(app.settings.name == "Default")
        #expect(Set(app.library.profiles.map(\.id)).count == 4)
    }

    @Test func bypassesAreLogged() {
        var app = AppState(deviceID: "phone", now: t0)
        #expect(app.logBypass(Bypass(at: t0, minutes: 1, deviceID: "phone")) == .history)
        #expect(app.bypasses.count == 1)
    }
}

@Suite struct FileStoreTests {
    func tempStore() -> FileStore {
        FileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("upomo-tests-\(UUID().uuidString)"))
    }

    @Test func missingFilesGiveDefaults() {
        let app = tempStore().load(deviceID: "mac", now: t0)
        #expect(app.library.profiles.count == 1)
        #expect(app.settings == .default)
        #expect(app.timer == .initial(settings: .default, now: .distantPast, deviceID: ""))
        #expect(app.sessions.isEmpty)
    }

    @Test func saveAndLoadRoundTrip() throws {
        let store = tempStore()
        var app = AppState(deviceID: "mac", now: t0)
        app.updateSettings { $0.name = "Saved" }
        app.perform(.start, now: t0)
        _ = app.tick(now: t0.plus(minutes: 30))
        app.logBypass(Bypass(at: t0.plus(minutes: 2), minutes: 1, deviceID: "mac"))
        try store.saveAll(app)

        let loaded = store.load(deviceID: "mac", now: t0.plus(minutes: 30))
        #expect(loaded.library == app.library)
        #expect(loaded.timer == app.timer)
        #expect(loaded.sessions == app.sessions)
        #expect(loaded.bypasses == app.bypasses)
    }

    @Test func onlyChangedPartsAreWritten() throws {
        let store = tempStore()
        var app = AppState(deviceID: "mac", now: t0)
        try store.save(app, changes: .timer)
        #expect(FileManager.default.fileExists(atPath: store.timerURL.path))
        #expect(!FileManager.default.fileExists(atPath: store.libraryURL.path))
        app.updateSettings { $0.name = "X" }
        try store.save(app, changes: .library)
        #expect(store.load(deviceID: "mac", now: t0).settings.name == "X")
    }

    @Test func corruptFilesAreMovedAsideNotLost() throws {
        let store = tempStore()
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: store.historyURL)
        let app = store.load(deviceID: "mac", now: t0)
        #expect(app.sessions.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        #expect(files.contains { $0.hasPrefix("history.json.corrupt-") })
        #expect(!files.contains("history.json"))
    }
}
