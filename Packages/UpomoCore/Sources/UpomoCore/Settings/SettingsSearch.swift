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
    /// A plain-language explanation, shown behind an ⓘ button. Only for settings whose name
    /// doesn't say enough on its own.
    public var help: String?

    public init(_ id: String, _ title: String, page: String, section: String, aliases: [String] = [],
                platforms: Set<Platform> = [.mac, .iPhone], help: String? = nil) {
        self.id = id
        self.title = title
        self.page = page
        self.section = section
        self.aliases = aliases
        self.platforms = platforms
        self.help = help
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
            let context = words(item.section) + words(item.page) + words(item.help ?? "")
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
    /// The catalog entry for a settings row, e.g. to show its explanation.
    public static func item(_ id: String) -> SettingsSearchItem? {
        catalog.first { $0.id == id }
    }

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
              aliases: ["cycle", "set", "rounds", "interval", "frequency", "pomodoros"],
              help: "A set is this many focus blocks. After the last one you get a long break instead of a short one, then a new set starts. The dots under the timer show how far through the set you are."),
        .init("idlePause.enabled", "Pause when you step away", page: "timer", section: "When you step away",
              aliases: ["idle", "away", "afk", "auto pause", "automatic", "inactive", "keyboard", "mouse", "lid", "sleep", "leave", "desk"],
              platforms: [.mac],
              help: "If the Mac sees no keyboard or mouse input for this long during a focus block, the timer pauses, set back to your last input so the time you were away doesn’t count. Closing the lid or letting the Mac sleep counts as stepping away from that moment. It never undoes a button you pressed since, e.g. resuming on your iPhone."),
        .init("idlePause.afterMin", "Pause after", page: "timer", section: "When you step away",
              aliases: ["idle", "away", "afk", "auto pause", "inactive", "minutes", "timeout"], platforms: [.mac]),
        .init("idlePause.duringBreaks", "Pause breaks too", page: "timer", section: "When you step away",
              aliases: ["idle", "away", "afk", "rest"], platforms: [.mac],
              help: "Off: breaks keep running while you’re away, since being away is the point of a break. On: breaks pause too, so you get the rest of your break when you come back."),
        .init("idlePause.autoResume", "Resume when you’re back", page: "timer", section: "When you step away",
              aliases: ["auto resume", "automatic", "continue", "return", "back", "idle", "away", "afk"], platforms: [.mac],
              help: "The first key press or mouse movement after an automatic pause starts the timer again. A pause you made yourself is never resumed for you."),
        .init("durations.resetAfterInactivity", "Reset after inactivity", page: "timer", section: "When you step away",
              aliases: ["sleep", "overnight", "idle", "away", "timeout", "abandon", "forget", "new day", "restart"],
              help: "If you don’t touch the timer for this long, the set starts over from the first focus block, so you don’t come back to a half-finished set and old reminders. Blocks you finished still count in your history and stats; a block that was cut off (e.g. paused and forgotten) is saved as unfinished, not as a pomodoro."),
        .init("durations.resetAfterMin", "Reset after", page: "timer", section: "When you step away",
              aliases: ["sleep", "overnight", "idle", "away", "timeout", "hours", "inactive"]),
        .init("autoStart.breaks", "Start breaks automatically", page: "timer", section: "Starting the next phase",
              aliases: ["auto", "automatic", "continue", "chain", "autostart"],
              help: "When on, a break begins the moment a focus block ends. When off, upomo waits for you to press Start, and the reminders below can nudge you if you forget."),
        .init("autoStart.work", "Start focus automatically", page: "timer", section: "Starting the next phase",
              aliases: ["auto", "automatic", "continue", "chain", "autostart", "work", "pomodoro"],
              help: "When on, the next focus block begins the moment a break ends. When off, upomo waits for you to press Start."),

        // Alerts
        .init("phaseEnd.color", "Change colour when time's up", page: "alerts", section: "When time's up",
              aliases: ["color", "highlight", "green", "tint", "finished", "done", "end"],
              help: "When a phase ends, the menu bar icon and the iPhone Live Activity turn this colour until you start the next one, so you can tell at a glance that the timer is waiting for you."),
        .init("phaseEnd.highlightColor", "Time's up colour", page: "alerts", section: "When time's up",
              aliases: ["color", "highlight", "green", "tint"]),
        .init("phaseEnd.sound", "Sound", page: "alerts", section: "When time's up",
              aliases: ["chime", "audio", "ding", "alarm", "noise", "beep", "volume", "tink"]),
        .init("phaseEnd.haptic", "Haptic", page: "alerts", section: "When time's up",
              aliases: ["vibrate", "vibration", "buzz", "taptic", "feedback"],
              help: "A short vibration on iPhone, or a tap on a Force Touch trackpad on Mac. Plays while upomo is open."),
        .init("phaseEnd.banner", "Banner notification", page: "alerts", section: "When time's up",
              aliases: ["notification", "notify", "alert", "popup", "push", "message"],
              help: "A notification that also appears when upomo is in the background or your phone is locked. Leave it off for a quieter alert: just the colour change and sound."),
        .init("idleNudge", "Reminders if you don't start", page: "alerts", section: "If you don't start the next phase",
              aliases: ["nudge", "idle", "yellow", "remind", "nag", "repeat", "waiting", "forgot", "colour", "color"],
              help: "If a phase ends and you don’t start the next one, reminders step in after the time you set. A colour reminder tints the menu bar icon and Live Activity (yellow by default); a banner reminder sends a notification. Repeating reminders keep going until you press Start."),

        .init("display.liveActivity", "iPhone Live Activity", page: "alerts", section: "On the Lock Screen",
              aliases: ["lock screen", "dynamic island", "widget", "mac menu bar", "mirroring", "duplicate", "pill"],
              help: "Shows the timer on your iPhone’s Lock Screen and in the Dynamic Island. macOS also copies iPhone Live Activities into the Mac menu bar, and apps can’t prevent that. “Only timers started on iPhone” avoids a second timer on your Mac when you start from the Mac; timers you start on the iPhone still show."),

        // Controls
        .init("controls.confirmStop", "Confirm before stopping", page: "controls", section: "Stopping",
              aliases: ["stop", "reset", "accidental", "misclick", "are you sure", "safety", "confirmation"],
              help: "Stop throws away the current block and starts a fresh set. With this on, Stop asks once more first, so a misclick can’t reset your progress. It’s skipped in “Strict + hold to stop” mode, where holding the button already confirms."),
        .init("display.showCountdown", "Show countdown in menu bar", page: "controls", section: "Menu bar",
              aliases: ["timer", "clock", "status bar", "top bar", "remaining", "time left", "numbers"],
              platforms: [.mac]),
        .init("display.showSeconds", "Show seconds", page: "controls", section: "Menu bar",
              aliases: ["clock", "precision"], platforms: [.mac]),
        .init("display.showPhaseIcon", "Show phase icon", page: "controls", section: "Menu bar",
              aliases: ["icon", "symbol", "image"], platforms: [.mac]),
        .init("display.theme", "Theme", page: "controls", section: "Appearance",
              aliases: ["utheme", "colours", "colors", "dark", "light", "dark mode", "color", "palette", "appearance", "accent"],
              platforms: [.mac],
              help: "“Follow utheme” takes the timer menu, settings and stats colours from the utheme theme switcher and changes with it straight away. Without utheme installed, it looks the same as “System”."),
        .init("shortcuts.openMenu", "Open timer menu shortcut", page: "controls", section: "Keyboard shortcuts",
              aliases: ["hotkey", "global", "keyboard", "key", "popover", "show"], platforms: [.mac],
              help: "Opens the timer menu from any app, so it must include ⌘, ⌃ or ⌥. The other shortcuts only work while the timer menu is open."),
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
              aliases: ["switch", "preset", "mode", "change profile"],
              help: "A profile is a complete set of settings. Keep several, e.g. “Deep work” and “Test (1 min)”, and switch between them here. The active profile syncs to your other devices."),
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
              aliases: ["code", "pair", "password", "link", "connect"],
              help: "Your Mac and iPhone only sync with devices that know the same code. The code itself is never sent, but a short code can be guessed, so it keeps out casual connections rather than a determined attacker."),

        // App blocking
        .init("gating.mode", "App blocking mode", page: "blocking", section: "iPhone app blocking",
              aliases: ["block", "distraction", "screen time", "apps", "lock", "strict", "gating", "shield"],
              help: "Nudge: blocked apps show a screen with “Open for a few minutes”, and every bypass is counted in Stats. Strict: no way past the block until the focus block ends. Strict + hold to stop: like Strict, and ending a focus block early means holding the Stop button."),
        .init("gating.bypassMinutes", "“Open for” time", page: "blocking", section: "iPhone app blocking",
              aliases: ["bypass", "allow", "unlock", "grace", "exception"],
              help: "In Nudge mode, how long a blocked app stays open after you choose to open it anyway."),
        .init("gating.holdToStopSeconds", "Hold to stop", page: "blocking", section: "iPhone app blocking",
              aliases: ["friction", "hold", "long press", "stop"],
              help: "In “Strict + hold to stop” mode, how long you have to hold Stop to end a focus block early."),
        .init("gating.duringBreaks", "Block apps during breaks", page: "blocking", section: "iPhone app blocking",
              aliases: ["rest", "break list", "separate list"],
              help: "Off: all apps are free during breaks. Same apps: keep blocking the focus list. Separate list: block a different set of apps during breaks."),
    ]
}
