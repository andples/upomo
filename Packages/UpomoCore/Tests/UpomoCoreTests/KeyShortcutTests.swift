import Foundation
import Testing
@testable import UpomoCore

@Suite struct KeyShortcutTests {
    @Test(arguments: [
        ("cmd+shift+p", "cmd+shift+p", "⇧⌘P"),
        ("Shift+Command+P", "cmd+shift+p", "⇧⌘P"),
        ("p", "p", "P"),
        ("ctrl+opt+space", "opt+ctrl+space", "⌃⌥Space"),
        ("alt+,", "opt+,", "⌥,"),
        ("cmd++", "cmd++", "⌘+"),
        ("return", "return", "↩"),
    ])
    func parsesAndPrints(input: String, text: String, display: String) throws {
        let shortcut = try #require(KeyShortcut(input))
        #expect(shortcut.text == text)
        #expect(shortcut.display == display)
        #expect(KeyShortcut(shortcut.text) == shortcut, "canonical text round-trips")
    }

    @Test func canonicalOrder() {
        #expect(KeyShortcut.canonical("Shift+Cmd+P") == "cmd+shift+p")
        #expect(KeyShortcut.canonical(Settings.default.shortcuts.openMenu) == Settings.default.shortcuts.openMenu)
        #expect(KeyShortcut.canonical("  ") == "")
        #expect(KeyShortcut.canonical("cmd+") == nil)
    }

    @Test(arguments: ["", "cmd+", "cmd+cmd+p", "hyper+p", "pp", "cmd+shift", "é", "f13"])
    func rejectsMalformed(input: String) {
        #expect(KeyShortcut(input) == nil)
    }

    @Test func systemWideNeedsARealModifier() {
        #expect(KeyShortcut("cmd+shift+p")!.hasCommandLikeModifier)
        #expect(!KeyShortcut("shift+p")!.hasCommandLikeModifier)
        #expect(!KeyShortcut("p")!.hasCommandLikeModifier)
    }

    @Test func defaults() {
        let s = Settings.default.shortcuts
        #expect(s.openMenu == "cmd+shift+p")
        #expect([s.startPause, s.skip, s.stop, s.openSettings] == ["p", "s", "x", "cmd+,"])
        #expect(SettingsIO.validate(.default).isEmpty)
    }

    func problems(_ edit: (inout Settings.Shortcuts) -> Void) -> [String] {
        var settings = Settings.default
        edit(&settings.shortcuts)
        return SettingsIO.validate(settings)
    }

    @Test func validation() {
        #expect(problems { $0.openMenu = "p" } == ["shortcuts.openMenu needs cmd, ctrl or opt (it works in every app)"])
        #expect(problems { $0.skip = "cmd+" } == [#"shortcuts.skip isn't a shortcut like "cmd+shift+p" or "p""#])
        #expect(problems { $0.stop = "P" } == ["shortcuts.stop is the same key as shortcuts.startPause"])
        #expect(problems { $0.openSettings = "s" } == ["shortcuts.openSettings is the same key as shortcuts.skip"])
        #expect(problems { $0.openMenu = ""; $0.stop = "" }.isEmpty, "empty turns a shortcut off")
    }

    @Test func roundTripsAndOldFilesGetDefaults() throws {
        var settings = Settings.default
        settings.shortcuts = .init(openMenu: "ctrl+opt+t", startPause: "space", skip: "", stop: "delete")
        #expect(try SettingsIO.importSettings(SettingsIO.export(settings)) == settings)
        #expect(try SettingsIO.importSettings(Data("{}".utf8)).shortcuts == .init())
    }
}
