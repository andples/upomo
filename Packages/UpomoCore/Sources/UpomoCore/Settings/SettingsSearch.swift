import Foundation

/// One searchable setting: where it lives and the words people might use for it.
public struct SettingsSearchItem: Equatable, Hashable, Sendable, Identifiable {
    public enum Platform: Sendable { case mac, iPhone }

    /// Stable anchor, usually the settings key path (`durations.workMin`).
    public var id: String
    public var title: String
    /// Settings page ID: `timer`, `alerts`, `controls`, `profiles`, `sync`, `blocking`.
    public var page: String
    public var section: String
    /// Hidden synonyms that also find this setting.
    public var aliases: [String]
    public var platforms: Set<Platform>

    public init(_ id: String, _ title: String, page: String, section: String, aliases: [String] = [],
                platforms: Set<Platform> = [.mac, .iPhone]) {
        self.id = id
        self.title = title
        self.page = page
        self.section = section
        self.aliases = aliases
        self.platforms = platforms
    }
}

/// Finds settings by title, section or hidden aliases. Every word typed must match the start of
/// some word of the item; matches in the title rank above aliases, which rank above the section.
public enum SettingsSearch {
    public static let pageIDs = ["timer", "alerts", "controls", "profiles", "sync", "blocking"]

    public static func search(_ query: String, platform: SettingsSearchItem.Platform,
                              in items: [SettingsSearchItem] = catalog) -> [SettingsSearchItem] {
        let tokens = words(query)
        guard !tokens.isEmpty else { return [] }
        let scored: [(item: SettingsSearchItem, score: Int, index: Int)] = items.enumerated().compactMap { index, item in
            guard item.platforms.contains(platform) else { return nil }
            let title = words(item.title)
            let aliases = item.aliases.flatMap(words)
            let context = words(item.section) + words(item.page)
            var score = 0
            for token in tokens {
                if title.contains(where: { $0.hasPrefix(token) }) {
                    score += title.contains(token) ? 4 : 3
                } else if aliases.contains(where: { $0.hasPrefix(token) }) {
                    score += aliases.contains(token) ? 3 : 2
                } else if context.contains(where: { $0.hasPrefix(token) }) {
                    score += 1
                } else {
                    return nil
                }
            }
            if normalize(item.title).hasPrefix(normalize(query)) { score += 2 }
            return (item, score, index)
        }
        return scored.sorted { ($0.score, -$0.index) > ($1.score, -$1.index) }.map(\.item)
    }

    /// Lowercased, accent-free words; punctuation splits words ("Start / pause" → start, pause).
    static func words(_ text: String) -> [String] {
        normalize(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
    }

    /// Every setting the settings screen shows, in page order.
    public static let catalog: [SettingsSearchItem] = [
        // Timer
        .init("durations.workMin", "Focus length", page: "timer", section: "Focus & break lengths",
              aliases: ["pomodoro", "work", "duration", "session", "block", "minutes", "time", "how long"]),
        .init("durations.shortBreakMin", "Short break length", page: "timer", section: "Focus & break lengths",
              aliases: ["rest", "pause", "duration", "minutes"]),
        .init("durations.longBreakEnabled", "Long breaks", page: "timer", section: "Focus & break lengths",
              aliases: ["rest", "big break", "extended break"]),
        .init("durations.longBreakMin", "Long break length", page: "timer", section: "Focus & break lengths",
              aliases: ["rest", "duration", "minutes"]),
        .init("durations.longBreakEvery", "Long break every N focus blocks", page: "timer", section: "Focus & break lengths",
              aliases: ["cycle", "set", "rounds", "interval", "frequency", "pomodoros"]),
        .init("autoStart.breaks", "Start breaks automatically", page: "timer", section: "Starting the next phase",
              aliases: ["auto", "automatic", "continue", "chain", "autostart"]),
        .init("autoStart.work", "Start focus automatically", page: "timer", section: "Starting the next phase",
              aliases: ["auto", "automatic", "continue", "chain", "autostart", "work", "pomodoro"]),

        // Alerts
        .init("phaseEnd.color", "Change colour when time's up", page: "alerts", section: "When time's up",
              aliases: ["color", "highlight", "green", "tint", "finished", "done", "end"]),
        .init("phaseEnd.highlightColor", "Time's up colour", page: "alerts", section: "When time's up",
              aliases: ["color", "highlight", "green", "tint"]),
        .init("phaseEnd.sound", "Sound", page: "alerts", section: "When time's up",
              aliases: ["chime", "audio", "ding", "alarm", "noise", "beep", "volume", "tink"]),
        .init("phaseEnd.haptic", "Haptic", page: "alerts", section: "When time's up",
              aliases: ["vibrate", "vibration", "buzz", "taptic", "feedback"]),
        .init("phaseEnd.banner", "Banner notification", page: "alerts", section: "When time's up",
              aliases: ["notification", "notify", "alert", "popup", "push", "message"]),
        .init("idleNudge", "Reminders if you don't start", page: "alerts", section: "If you don't start the next phase",
              aliases: ["nudge", "idle", "yellow", "remind", "nag", "repeat", "waiting", "forgot", "colour", "color"]),

        .init("display.liveActivity", "Live Activity", page: "alerts", section: "On the Lock Screen",
              aliases: ["lock screen", "dynamic island", "widget", "mac menu bar", "mirroring", "duplicate", "pill"],
              platforms: [.iPhone]),

        // Controls
        .init("controls.confirmStop", "Confirm before stopping", page: "controls", section: "Stopping",
              aliases: ["stop", "reset", "accidental", "misclick", "are you sure", "safety", "confirmation"]),
        .init("display.showCountdown", "Show countdown in menu bar", page: "controls", section: "Menu bar",
              aliases: ["timer", "clock", "status bar", "top bar", "remaining", "time left", "numbers"],
              platforms: [.mac]),
        .init("display.showSeconds", "Show seconds", page: "controls", section: "Menu bar",
              aliases: ["clock", "precision"], platforms: [.mac]),
        .init("display.showPhaseIcon", "Show phase icon", page: "controls", section: "Menu bar",
              aliases: ["icon", "symbol", "image"], platforms: [.mac]),
        .init("shortcuts.openMenu", "Open timer menu shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "global", "keyboard", "key", "popover", "show"], platforms: [.mac]),
        .init("shortcuts.startPause", "Start / pause shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "keyboard", "key", "play", "resume"], platforms: [.mac]),
        .init("shortcuts.skip", "Skip shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "keyboard", "key", "next"], platforms: [.mac]),
        .init("shortcuts.stop", "Stop shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "keyboard", "key", "reset"], platforms: [.mac]),
        .init("shortcuts.openSettings", "Open settings shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "keyboard", "key", "preferences", "options"], platforms: [.mac]),

        // Profiles
        .init("profile.active", "Active profile", page: "profiles", section: "Active profile",
              aliases: ["switch", "preset", "mode", "change profile"]),
        .init("profile.name", "Profile name", page: "profiles", section: "Active profile",
              aliases: ["rename", "title"]),
        .init("profile.manage", "New, duplicate or delete a profile", page: "profiles", section: "Manage",
              aliases: ["add", "create", "copy", "remove", "preset"]),
        .init("profile.import", "Import settings", page: "profiles", section: "Import & export",
              aliases: ["load", "open", "file", "json", "restore", "backup"]),
        .init("profile.export", "Export settings", page: "profiles", section: "Import & export",
              aliases: ["save", "share", "file", "json", "backup"]),

        // Sync
        .init("sync.enabled", "Sync with nearby devices", page: "sync", section: "Sync with your other devices",
              aliases: ["iphone", "mac", "connect", "pair", "devices", "bluetooth", "wifi", "continuity", "phone"]),
        .init("sync.pairingCode", "Pairing code", page: "sync", section: "Sync with your other devices",
              aliases: ["code", "pair", "password", "link", "connect"]),

        // App blocking
        .init("gating.mode", "App blocking mode", page: "blocking", section: "iPhone app blocking",
              aliases: ["block", "distraction", "screen time", "apps", "lock", "strict", "gating", "shield"]),
        .init("gating.bypassMinutes", "“Open for” time", page: "blocking", section: "iPhone app blocking",
              aliases: ["bypass", "allow", "unlock", "grace", "exception"]),
        .init("gating.holdToStopSeconds", "Hold to stop", page: "blocking", section: "iPhone app blocking",
              aliases: ["friction", "hold", "long press", "stop"]),
        .init("gating.duringBreaks", "Block apps during breaks", page: "blocking", section: "iPhone app blocking",
              aliases: ["rest", "break list", "separate list"]),
    ]
}
