import Foundation
import Testing
@testable import UpomoCore

@Suite struct SettingsIOTests {
    /// The sketch from DESIGN.md.
    let designSketch = """
    {
      "schemaVersion": 1,
      "name": "Default",
      "durations": { "workMin": 25, "shortBreakMin": 5, "longBreakMin": 15, "longBreakEvery": 4, "longBreakEnabled": true },
      "autoStart": { "breaks": false, "work": false },
      "phaseEnd": { "color": true, "sound": "soft", "haptic": true, "banner": false },
      "idleNudge": [
        { "afterMin": 5,  "type": "color", "color": "#FFD60A" },
        { "afterMin": 15, "type": "banner", "repeat": false, "sound": false }
      ],
      "gating": {
        "mode": "nudge",
        "bypassMinutes": 1,
        "holdToStopSeconds": 5,
        "duringBreaks": "off"
      }
    }
    """

    func customSettings() -> Settings {
        Settings(
            name: "Deep work",
            durations: .init(workMin: 50, shortBreakMin: 10, longBreakMin: 30, longBreakEvery: 3, longBreakEnabled: false),
            autoStart: .init(breaks: true, work: false),
            phaseEnd: .init(color: false, highlightColor: "#0A84FF", sound: .standard, haptic: false, banner: true),
            idleNudge: [
                .init(enabled: false, afterMin: 0.5, type: .color, color: "#FF0000"),
                .init(afterMin: 2, type: .banner, repeats: true, repeatEveryMin: 1, sound: true),
            ],
            gating: .init(mode: .strictHoldToStop, bypassMinutes: 3, holdToStopSeconds: 10, duringBreaks: .separateList),
            display: .init(showCountdown: true, showSeconds: false, showPhaseIcon: false, theme: .system),
            shortcuts: .init(openMenu: "ctrl+opt+t", startPause: "space", skip: "", stop: "delete"),
            controls: .init(confirmStop: false)
        )
    }

    @Test func designSketchDecodesToDefaults() throws {
        let settings = try SettingsIO.importSettings(Data(designSketch.utf8))
        #expect(settings == .default)
    }

    @Test func exportImportRoundTrip() throws {
        let original = customSettings()
        let data = try SettingsIO.export(original)
        let imported = try SettingsIO.importSettings(data)
        #expect(imported == original)
        // Re-exporting is byte-identical (sorted keys), so files diff cleanly.
        #expect(try SettingsIO.export(imported) == data)
    }

    @Test func exportUsesDocumentedKeys() throws {
        let json = String(decoding: try SettingsIO.export(.default), as: UTF8.self)
        #expect(json.contains("\"schemaVersion\" : 1"))
        #expect(json.contains("\"repeat\" : false"))
        #expect(!json.contains("repeats"))
    }

    @Test func stopConfirmationIsOnByDefault() throws {
        #expect(Settings.default.controls.confirmStop)
        #expect(try SettingsIO.importSettings(Data(#"{ "controls": {} }"#.utf8)).controls.confirmStop)
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let settings = try SettingsIO.importSettings(Data(#"{ "durations": { "workMin": 45 } }"#.utf8))
        var expected = Settings.default
        expected.durations.workMin = 45
        #expect(settings == expected)

        let empty = try SettingsIO.importSettings(Data("{}".utf8))
        #expect(empty == .default)
    }

    @Test func unknownKeysAreIgnored() throws {
        let json = #"{ "futureFeature": true, "durations": { "workMin": 30, "turbo": 9 }, "name": "X" }"#
        let settings = try SettingsIO.importSettings(Data(json.utf8))
        #expect(settings.durations.workMin == 30)
        #expect(settings.name == "X")
    }

    @Test func malformedJSONIsRejected() {
        #expect(throws: SettingsIOError.self) { try SettingsIO.importSettings(Data("{ nope".utf8)) }
        #expect(throws: SettingsIOError.self) { try SettingsIO.importSettings(Data("[1, 2]".utf8)) }
    }

    @Test func wrongTypesAndUnknownEnumCasesAreInvalid() {
        for json in [
            #"{ "durations": { "workMin": "twenty" } }"#,
            #"{ "gating": { "mode": "lenient" } }"#,
            #"{ "phaseEnd": { "sound": "airhorn" } }"#,
        ] {
            #expect(throws: SettingsIOError.self, "\(json)") { try SettingsIO.importSettings(Data(json.utf8)) }
        }
    }

    @Test func outOfRangeValuesAreInvalid() {
        let cases: [(String, String)] = [
            (#"{ "durations": { "workMin": 0 } }"#, "durations.workMin"),
            (#"{ "durations": { "longBreakEvery": 0 } }"#, "durations.longBreakEvery"),
            (#"{ "idleNudge": [ { "afterMin": -1, "type": "color" } ] }"#, "idleNudge[0].afterMin"),
            (#"{ "idleNudge": [ { "afterMin": 1, "type": "color", "color": "yellow" } ] }"#, "idleNudge[0].color"),
            (#"{ "idleNudge": [ { "afterMin": 1, "type": "banner", "repeat": true, "repeatEveryMin": 0 } ] }"#, "idleNudge[0].repeatEveryMin"),
            (#"{ "gating": { "bypassMinutes": 0 } }"#, "gating.bypassMinutes"),
            (#"{ "gating": { "holdToStopSeconds": 600 } }"#, "gating.holdToStopSeconds"),
            (#"{ "name": "   " }"#, "name"),
            (#"{ "phaseEnd": { "highlightColor": "green" } }"#, "phaseEnd.highlightColor"),
        ]
        for (json, field) in cases {
            do {
                _ = try SettingsIO.importSettings(Data(json.utf8))
                Issue.record("expected \(field) to be rejected")
            } catch let SettingsIOError.invalid(problems) {
                #expect(problems.contains { $0.hasPrefix(field) }, "\(problems)")
            } catch {
                Issue.record("unexpected error \(error)")
            }
        }
    }

    @Test func newerSchemaVersionIsRejected() {
        #expect(throws: SettingsIOError.unsupportedVersion(2)) {
            try SettingsIO.importSettings(Data(#"{ "schemaVersion": 2 }"#.utf8))
        }
    }

    @Test func migrationsRunInOrder() throws {
        // A hypothetical v1 → v2 → v3 history: v2 renamed "minutes" to "workMin", v3 added a name.
        let migrations: [Int: SettingsIO.Migration] = [
            1: { old in
                var new = old
                if let minutes = old["minutes"] { new["durations"] = ["workMin": minutes] }
                new["minutes"] = nil
                return new
            },
            2: { old in
                var new = old
                new["name"] = "Migrated"
                return new
            },
        ]
        let v1: [String: Any] = ["schemaVersion": 1, "minutes": 40]
        let migrated = try SettingsIO.migrate(v1, to: 3, using: migrations)
        #expect(migrated["schemaVersion"] as? Int == 3)
        #expect((migrated["durations"] as? [String: Any])?["workMin"] as? Int == 40)
        #expect(migrated["name"] as? String == "Migrated")
        #expect(migrated["minutes"] == nil)

        #expect(throws: SettingsIOError.unsupportedVersion(1)) {
            try SettingsIO.migrate(v1, to: 3, using: [:])
        }
    }

    @Test func libraryRoundTrip() throws {
        var library = ProfileLibrary.makeDefault()
        let deepID = library.add(customSettings(), activate: true)
        let data = try SettingsIO.export(library)

        let imported = try SettingsIO.importLibrary(data)
        #expect(imported == library)
        #expect(imported.activeID == deepID)
        #expect(imported.active.name == "Deep work")
        #expect(try SettingsIO.export(imported) == data)

        guard case .library(let viaFile) = try SettingsIO.importFile(data) else {
            Issue.record("expected a library")
            return
        }
        #expect(viaFile == library)
    }

    @Test func importFileDetectsSingleProfile() throws {
        let data = try SettingsIO.export(customSettings())
        #expect(try SettingsIO.importFile(data) == .profile(customSettings()))
    }

    @Test func libraryValidatesEveryProfile() {
        let json = #"{ "profiles": [ { "settings": {} }, { "settings": { "durations": { "workMin": -5 } } } ] }"#
        #expect(throws: SettingsIOError.invalid(["profiles[1].durations.workMin must be between 0 and 1440 minutes"])) {
            try SettingsIO.importLibrary(Data(json.utf8))
        }
        #expect(throws: SettingsIOError.self) { try SettingsIO.importLibrary(Data(#"{ "profiles": [] }"#.utf8)) }
    }

    @Test func libraryFixesUnknownActiveIDAndDuplicateIDs() throws {
        let id = UUID().uuidString
        let json = """
        { "activeID": "\(UUID().uuidString)",
          "profiles": [ { "id": "\(id)", "settings": { "name": "A" } }, { "id": "\(id)", "settings": { "name": "B" } } ] }
        """
        let library = try SettingsIO.importLibrary(Data(json.utf8))
        #expect(library.profiles.count == 2)
        #expect(Set(library.profiles.map(\.id)).count == 2)
        #expect(library.active.name == "A")
    }

    @Test func sampleTestProfileImports() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Samples/test-1min.upomo.json")
        let settings = try SettingsIO.importSettings(Data(contentsOf: url))
        #expect(settings.durations.workMin == 1)
        #expect(settings.idleNudge.map(\.afterMin) == [0.5, 1])
    }

    @Test func profileLibraryEditing() {
        var library = ProfileLibrary.makeDefault()
        let firstID = library.activeID
        let secondID = library.add(customSettings())
        #expect(library.activeID == firstID)

        library.activate(secondID)
        #expect(library.active.name == "Deep work")

        library.active.name = "Renamed"
        #expect(library.profiles.first { $0.id == secondID }?.settings.name == "Renamed")

        library.remove(secondID)
        #expect(library.activeID == firstID)
        library.remove(firstID)
        #expect(library.profiles.count == 1, "the last profile can't be removed")
    }
}
