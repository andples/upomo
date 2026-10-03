import Foundation
import Testing
@testable import UpomoCore

@Suite struct MergeTests {
    let profileID = UUID()

    @Test func laterWriteWins() {
        let mac = makeEngine(device: "mac").start(freshState(device: "mac"), now: t0).state
        let phone = makeEngine(device: "phone").start(freshState(device: "phone"), now: t0.plus(minutes: 1)).state
        #expect(Merge.lww(mac, phone) == phone)
        #expect(Merge.lww(phone, mac) == phone)
    }

    @Test func tieBreaksOnDeviceID() {
        let a = makeEngine(device: "a").start(freshState(device: "a"), now: t0).state
        let b = makeEngine(device: "b").start(freshState(device: "b"), now: t0).state
        #expect(Merge.lww(a, b) == b)
        #expect(Merge.lww(b, a) == b)
    }

    @Test func optionalLWW() {
        let s = freshState()
        #expect(Merge.lww(s, nil) == s)
        #expect(Merge.lww(nil, s) == s)
        #expect(Merge.lww(nil as TimerState?, nil) == nil)
    }

    @Test func lateCatchUpDoesNotOverrideUserAction() {
        // Both devices share a running work block. The phone goes offline; after the block ends the
        // user starts the break on the Mac. The phone notices the end only later.
        let mac = makeEngine(device: "mac")
        let phone = makeEngine(device: "phone")
        let shared = mac.start(freshState(), now: t0).state

        let macState = mac.start(shared, now: t0.plus(minutes: 27)).state
        let phoneState = phone.advance(shared, now: t0.plus(minutes: 60)).state

        let merged = Merge.lww(macState, phoneState)
        #expect(merged == macState)
        #expect(merged.phase == .shortBreak)
        #expect(merged.startedAt == t0.plus(minutes: 27))
    }

    @Test func offlineActionsOnBothDevicesConverge() {
        let mac = makeEngine(device: "mac")
        let phone = makeEngine(device: "phone")
        let shared = mac.start(freshState(), now: t0).state

        // Offline: Mac pauses at 10, phone skips at 12.
        let macT = mac.pause(shared, now: t0.plus(minutes: 10))
        let phoneT = phone.skip(shared, now: t0.plus(minutes: 12))

        let macSide = SyncSnapshot(state: macT.state, sessions: macT.sessions)
        let phoneSide = SyncSnapshot(state: phoneT.state, sessions: phoneT.sessions)
        let a = macSide.merging(phoneSide)
        let b = phoneSide.merging(macSide)
        #expect(a == b)
        #expect(a.state == phoneT.state, "the most recent action wins")
        #expect(a.sessions.count == 1)
    }

    @Test func sameBlockRecordedOnBothDevicesIsNotDoubleCounted() {
        let mac = makeEngine(device: "mac")
        let phone = makeEngine(device: "phone")
        let shared = mac.start(freshState(), now: t0).state

        let macSessions = mac.advance(shared, now: t0.plus(minutes: 26)).sessions
        let phoneSessions = phone.advance(shared, now: t0.plus(minutes: 40)).sessions
        let merged = Merge.sessions(macSessions, phoneSessions)
        #expect(merged.count == 1)
        #expect(merged == Merge.sessions(phoneSessions, macSessions))
    }

    @Test func conflictingRecordsOfSameBlockPreferEarlierEnd() {
        let mac = makeEngine(device: "mac")
        let phone = makeEngine(device: "phone")
        let shared = mac.start(freshState(), now: t0).state

        let skipped = mac.skip(shared, now: t0.plus(minutes: 10)).sessions
        let finished = phone.advance(shared, now: t0.plus(minutes: 30)).sessions
        #expect(skipped[0].id == finished[0].id)
        let merged = Merge.sessions(finished, skipped)
        #expect(merged == skipped)
        #expect(Merge.sessions(skipped, finished) == skipped)
    }

    @Test func sessionUnionIsSortedAndIdempotent() {
        let s1 = Session(phase: .work, startedAt: t0, endedAt: t0.plus(minutes: 25), plannedDuration: 1500, activeDuration: 1500, completed: true, deviceID: "mac")
        let s2 = Session(phase: .shortBreak, startedAt: t0.plus(minutes: 25), endedAt: t0.plus(minutes: 30), plannedDuration: 300, activeDuration: 300, completed: true, deviceID: "phone")
        let s3 = Session(phase: .work, startedAt: t0.plus(minutes: 30), endedAt: t0.plus(minutes: 55), plannedDuration: 1500, activeDuration: 1500, completed: true, deviceID: "mac")
        let merged = Merge.sessions([s3, s1], [s2, s1])
        #expect(merged == [s1, s2, s3])
        #expect(Merge.sessions(merged, merged) == merged)
        #expect(Merge.sessions([], merged) == merged)
    }

    @Test func bypassUnion() {
        let b1 = Bypass(at: t0, minutes: 1, deviceID: "phone")
        let b2 = Bypass(at: t0.plus(minutes: 3), minutes: 1, deviceID: "phone")
        #expect(Merge.bypasses([b2], [b1, b2]) == [b1, b2])
    }

    @Test func settingsSyncByLWW() {
        var deep = Settings.default
        deep.name = "Deep"
        let old = SyncedSettings(profileID: profileID, settings: .default, updatedAt: t0, updatedBy: "mac")
        let new = SyncedSettings(profileID: profileID, settings: deep, updatedAt: t0.plus(minutes: 1), updatedBy: "phone")
        let merged = SyncSnapshot(settings: old).merging(SyncSnapshot(settings: new))
        #expect(merged.settings == new)
    }

    @Test func messageRoundTrip() throws {
        let t = makeEngine().start(freshState(), now: t0)
        let done = makeEngine().advance(t.state, now: t0.plus(minutes: 30))
        let message = SyncMessage(
            senderID: "mac",
            sentAt: t0.plus(minutes: 30),
            snapshot: SyncSnapshot(
                state: done.state,
                settings: SyncedSettings(profileID: profileID, settings: .default, updatedAt: t0, updatedBy: "mac"),
                sessions: done.sessions,
                bypasses: [Bypass(at: t0.plus(minutes: 3), minutes: 1, deviceID: "phone")]
            )
        )
        let decoded = try SyncMessage.decode(message.encoded())
        #expect(decoded == message)
    }

    @Test func partialMessageMergesAsNoOpForMissingParts() throws {
        let local = SyncSnapshot(state: freshState(), settings: SyncedSettings(profileID: profileID, settings: .default, updatedAt: t0, updatedBy: "mac"))
        let incoming = SyncSnapshot(bypasses: [Bypass(at: t0, minutes: 1, deviceID: "phone")])
        let merged = local.merging(incoming)
        #expect(merged.state == local.state)
        #expect(merged.settings == local.settings)
        #expect(merged.bypasses.count == 1)
    }

    @Test func newerMessageVersionIsRejected() throws {
        var message = SyncMessage(senderID: "x", sentAt: t0, snapshot: SyncSnapshot())
        message.version = SyncMessage.currentVersion + 1
        let data = try message.encoded()
        #expect(throws: SyncMessageError.unsupportedVersion(SyncMessage.currentVersion + 1)) {
            try SyncMessage.decode(data)
        }
    }
}
