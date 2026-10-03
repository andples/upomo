import Foundation
import Testing
@testable import UpomoCore

/// Two devices exchanging snapshots through `AppState`, as the apps do over the network.
@Suite struct AppStateSyncTests {
    /// Sends `from`'s full snapshot to `to` via an encoded message, like the transport does.
    @discardableResult
    func send(_ from: AppState, to: inout AppState, sessionsSince: Date? = nil) throws -> AppState.Changes {
        let message = SyncMessage(senderID: from.deviceID, sentAt: from.lastTick, snapshot: from.syncSnapshot(sessionsSince: sessionsSince))
        return to.merge(try SyncMessage.decode(message.encoded()).snapshot)
    }

    @Test func startOnOneDeviceShowsOnTheOther() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        mac.perform(.start, now: t0.plus(minutes: 1))

        #expect(try send(mac, to: &phone) == [.timer])
        #expect(phone.timer == mac.timer)
        #expect(phone.timer.remaining(at: t0.plus(minutes: 2)) == minutes(24))
    }

    @Test func freshInstallNeverOverridesARunningTimer() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        mac.perform(.start, now: t0)
        // The phone app is installed (and launched) later.
        var phone = AppState(deviceID: "phone", now: t0.plus(minutes: 10))
        try send(phone, to: &mac)
        #expect(mac.timer.startedAt == t0)
        try send(mac, to: &phone)
        #expect(phone.timer.startedAt == t0)
    }

    @Test func offlineActionsConvergeOnTheLatest() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        mac.perform(.start, now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        try send(mac, to: &phone)

        // Offline: the Mac pauses at 5, the phone skips at 8.
        mac.perform(.pause, now: t0.plus(minutes: 5))
        phone.perform(.skip, now: t0.plus(minutes: 8))

        try send(mac, to: &phone)
        try send(phone, to: &mac)
        #expect(mac.timer == phone.timer)
        #expect(mac.timer.phase == .shortBreak, "the later skip wins")
        #expect(mac.sessions == phone.sessions)
        #expect(mac.sessions.count == 1)
    }

    @Test func historyIsCombinedWithoutDuplicates() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        mac.perform(.start, now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        try send(mac, to: &phone)
        // Both devices see the block end.
        _ = mac.tick(now: t0.plus(minutes: 26))
        _ = phone.tick(now: t0.plus(minutes: 27))
        phone.logBypass(Bypass(at: t0.plus(minutes: 3), minutes: 1, deviceID: "phone"))

        try send(phone, to: &mac)
        try send(mac, to: &phone)
        #expect(mac.sessions.count == 1)
        #expect(mac.bypasses.count == 1)
        #expect(mac.sessions == phone.sessions)
        #expect(mac.bypasses == phone.bypasses)
    }

    @Test func mergingTheSameSnapshotTwiceChangesNothing() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        mac.perform(.start, now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        try send(mac, to: &phone)
        #expect(try send(mac, to: &phone) == [], "echoes don't ping-pong")
    }

    @Test func settingsEditSyncsAndActivatesTheProfile() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        mac.updateSettings(now: t0.plus(minutes: 1)) { $0.durations.workMin = 50 }

        #expect(try send(mac, to: &phone) == [.library])
        #expect(phone.settings.durations.workMin == 50)
        #expect(phone.library.profiles.count == 1, "matched the Default profile by name")
        #expect(try send(phone, to: &mac) == [])
    }

    @Test func newerLocalSettingsAreKept() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        mac.updateSettings(now: t0.plus(minutes: 1)) { $0.durations.workMin = 50 }
        phone.updateSettings(now: t0.plus(minutes: 2)) { $0.durations.workMin = 30 }
        try send(mac, to: &phone)
        #expect(phone.settings.durations.workMin == 30)
        try send(phone, to: &mac)
        #expect(mac.settings.durations.workMin == 30)
    }

    @Test func switchingToANewProfileAddsItOnTheOtherDevice() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        var phone = AppState(deviceID: "phone", now: t0)
        var test = Settings.default
        test.name = "Test"
        mac.updateLibrary(now: t0.plus(minutes: 1)) { $0.add(test, activate: true) }

        try send(mac, to: &phone)
        #expect(phone.library.profiles.map(\.settings.name) == ["Default", "Test"])
        #expect(phone.settings.name == "Test")
        #expect(phone.library.activeID == mac.library.activeID, "keeps the sender's ID so later edits match")

        // Switching back to Default on the phone syncs back to the Mac's Default.
        let phoneDefault = phone.library.profiles[0].id
        phone.updateLibrary(now: t0.plus(minutes: 2)) { $0.activate(phoneDefault) }
        try send(phone, to: &mac)
        #expect(mac.settings.name == "Default")
        #expect(mac.library.profiles.count == 2)
    }

    @Test func partialHistoryOnlySendsRecentSessions() throws {
        var mac = AppState(deviceID: "mac", now: t0)
        mac.perform(.start, now: t0)
        _ = mac.tick(now: t0.plus(minutes: 26))
        mac.perform(.start, now: t0.plus(minutes: 26))
        _ = mac.tick(now: t0.plus(minutes: 32))
        #expect(mac.syncSnapshot().sessions.count == 2)
        #expect(mac.syncSnapshot(sessionsSince: t0.plus(minutes: 30)).sessions.count == 1)
    }

    @Test func settingsStampIsPersisted() throws {
        let store = FileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("upomo-sync-\(UUID().uuidString)"))
        var mac = AppState(deviceID: "mac", now: t0)
        mac.updateSettings(now: t0.plus(minutes: 1)) { $0.name = "Stamped" }
        try store.saveAll(mac)
        let loaded = store.load(deviceID: "mac", now: t0)
        #expect(loaded.settingsStamp == SyncStamp(updatedAt: t0.plus(minutes: 1), updatedBy: "mac"))
    }
}

@Suite struct PairingCodeTests {
    @Test func generatedCodesAreUsableAndUnambiguous() {
        let code = PairingCode.generate()
        #expect(code.count == PairingCode.length)
        #expect(PairingCode.isUsable(code))
        #expect(!code.contains { "01OI".contains($0) })
    }

    @Test func normalizeIgnoresCaseAndPunctuation() {
        #expect(PairingCode.normalize("ab3-k9z ") == "AB3K9Z")
        #expect(!PairingCode.isUsable("ab"))
        #expect(!PairingCode.isUsable(""))
    }

    @Test func invitationVerifies() {
        let invite = PairingInvitation(code: "ab3k9z", inviter: "mac", invitee: "phone")
        #expect(invite.isValid(code: "AB3-K9Z", invitee: "phone"))
    }

    @Test func invitationRejectsWrongCodeOrDevice() {
        let invite = PairingInvitation(code: "AB3K9Z", inviter: "mac", invitee: "phone")
        #expect(!invite.isValid(code: "AB3K9Y", invitee: "phone"))
        #expect(!invite.isValid(code: "AB3K9Z", invitee: "other-phone"))
        var forged = invite
        forged.deviceID = "attacker"
        #expect(!forged.isValid(code: "AB3K9Z", invitee: "phone"))
        #expect(!PairingInvitation(code: "", inviter: "mac", invitee: "phone").isValid(code: "", invitee: "phone"))
    }

    @Test func invitationRoundTripsAsContext() throws {
        let invite = PairingInvitation(code: "AB3K9Z", inviter: "mac", invitee: "phone")
        let decoded = try JSONDecoder().decode(PairingInvitation.self, from: JSONEncoder().encode(invite))
        #expect(decoded == invite)
    }
}
