import Foundation
import Testing
@testable import UpomoCore

@Suite struct SettingsSearchTests {
    func top(_ query: String, on platform: SettingsSearchItem.Platform = .mac) -> String? {
        SettingsSearch.search(query, platform: platform).first?.id
    }

    @Test(arguments: [
        ("focus", "durations.workMin"),
        ("pomodoro", "durations.workMin"),
        ("how long", "durations.workMin"),
        ("short", "durations.shortBreakMin"),
        ("vibrate", "phaseEnd.haptic"),
        ("chime", "phaseEnd.sound"),
        ("notification", "phaseEnd.banner"),
        ("nag", "idleNudge"),
        ("misclick", "controls.confirmStop"),
        ("top bar", "display.showCountdown"),
        ("hotkey global", "shortcuts.openMenu"),
        ("preferences", "shortcuts.openSettings"),
        ("backup", "profile.import"),
        ("rename", "profile.name"),
        ("bluetooth", "sync.enabled"),
        ("screen time", "gating.mode"),
        ("auto break", "autoStart.breaks"),
    ])
    func aliasesFindTheRightSetting(query: String, expected: String) {
        #expect(top(query) == expected, "\(SettingsSearch.search(query, platform: .mac).map(\.id))")
    }

    @Test func titleMatchesBeatAliasMatches() {
        // "sound" is the Sound title; "beep" is only an alias, but must still find it.
        #expect(top("sound") == "phaseEnd.sound")
        #expect(top("beep") == "phaseEnd.sound")
        // "colour" is in titles of two settings and an alias of reminders; titles come first.
        let ids = SettingsSearch.search("colour", platform: .mac).map(\.id)
        #expect(Array(ids.prefix(2)) == ["phaseEnd.color", "phaseEnd.highlightColor"])
        #expect(ids.contains("idleNudge"))
    }

    @Test func everyWordMustMatch() {
        #expect(SettingsSearch.search("focus zebra", platform: .mac).isEmpty)
        #expect(SettingsSearch.search("", platform: .mac).isEmpty)
        #expect(SettingsSearch.search("   ", platform: .mac).isEmpty)
    }

    @Test func prefixesCaseAndAccentsDontMatter() {
        #expect(top("FOC") == "durations.workMin")
        #expect(top("notif") == "phaseEnd.banner")
        #expect(top("Pâiring") == "sync.pairingCode")
    }

    @Test func macOnlySettingsAreHiddenOnIPhone() {
        #expect(top("hotkey", on: .iPhone) == nil)
        #expect(top("show seconds", on: .iPhone) == nil)
        #expect(top("vibrate", on: .iPhone) == "phaseEnd.haptic")
    }

    @Test func explanationsAreSearchableButRankBelowTitles() {
        #expect(top("mirroring") == "display.liveActivity")
        #expect(top("misclick") == "controls.confirmStop")
        // "trackpad" only appears in the Haptic explanation.
        #expect(top("trackpad") == "phaseEnd.haptic")
    }

    @Test func complicatedSettingsHaveExplanations() {
        for id in ["display.liveActivity", "durations.longBreakEvery", "idleNudge", "gating.mode", "sync.pairingCode", "controls.confirmStop"] {
            #expect(SettingsSearch.item(id)?.help?.isEmpty == false, "\(id) needs an explanation")
        }
        #expect(SettingsSearch.item("phaseEnd.sound")?.help == nil, "self-explanatory settings stay uncluttered")
    }

    @Test func catalogIsWellFormed() {
        let catalog = SettingsSearch.catalog
        #expect(Set(catalog.map(\.id)).count == catalog.count, "IDs are unique")
        #expect(catalog.allSatisfy { SettingsSearch.pageIDs.contains($0.page) })
        #expect(Set(catalog.map(\.page)) == Set(SettingsSearch.pageIDs), "every page has searchable settings")
    }

    @Test func everyExportedSettingIsSearchable() throws {
        // Walk the exported JSON so a new setting can't be added without a search entry.
        let json = try JSONSerialization.jsonObject(with: SettingsIO.export(.default)) as! [String: Any]
        var keys: [String] = []
        for (section, value) in json {
            if let object = value as? [String: Any] {
                keys += object.keys.map { "\(section).\($0)" }
            } else if value is [Any] {
                keys.append(section)
            }
        }
        let ids = Set(SettingsSearch.catalog.map(\.id))
        let missing = keys.filter { !ids.contains($0) }.sorted()
        #expect(missing.isEmpty, "add these to SettingsSearch.catalog: \(missing)")
    }
}
