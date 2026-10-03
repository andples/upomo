import Foundation

/// A keyboard shortcut stored in settings as readable text, e.g. `cmd+shift+p` or `p`.
/// An empty string means "no shortcut".
public struct KeyShortcut: Equatable, Hashable, Sendable {
    public enum Modifier: String, CaseIterable, Comparable, Sendable {
        // Declared in the order macOS displays them: ⌃⌥⇧⌘.
        case control, option, shift, command

        public var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }

        static let aliases: [String: Modifier] = [
            "cmd": .command, "command": .command,
            "shift": .shift,
            "opt": .option, "option": .option, "alt": .option,
            "ctrl": .control, "control": .control,
        ]

        public static func < (a: Modifier, b: Modifier) -> Bool {
            allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
        }
    }

    /// Keys with names; any other key is a single printable character.
    public static let namedKeys: [String: String] = [
        "space": "Space", "return": "↩", "tab": "⇥", "escape": "⎋", "delete": "⌫",
        "up": "↑", "down": "↓", "left": "←", "right": "→",
    ]

    /// Lowercased character (e.g. `p`, `1`, `,`) or a name from `namedKeys`.
    public var key: String
    public var modifiers: Set<Modifier>

    public init(key: String, modifiers: Set<Modifier> = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// Parses `cmd+shift+p`, `Ctrl+Option+Space`, `p`, … Returns `nil` for anything malformed.
    public init?(_ text: String) {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        // "cmd++" means command and the plus key.
        var tokens = parts
        if text.hasSuffix("++") { tokens = Array(parts.dropLast(2)) + ["+"] }
        guard let keyToken = tokens.last, !keyToken.isEmpty else { return nil }

        var modifiers: Set<Modifier> = []
        for token in tokens.dropLast() {
            guard let modifier = Modifier.aliases[token], !modifiers.contains(modifier) else { return nil }
            modifiers.insert(modifier)
        }
        if Self.namedKeys[keyToken] != nil {
            self.init(key: keyToken, modifiers: modifiers)
        } else if keyToken.count == 1, let c = keyToken.first, !c.isWhitespace, c.isASCII, !c.isNewline {
            self.init(key: keyToken, modifiers: modifiers)
        } else {
            return nil
        }
    }

    /// Canonical text form, as stored in settings: `cmd+shift+p` (modifiers as people say them).
    public var text: String {
        let order: [Modifier] = [.command, .shift, .option, .control]
        return (order.filter(modifiers.contains).map(Self.storedName) + [key]).joined(separator: "+")
    }

    /// How macOS menus show it: `⇧⌘P`, `P`, `⌥Space`.
    public var display: String {
        modifiers.sorted().map(\.symbol).joined() + (Self.namedKeys[key] ?? key.uppercased())
    }

    /// Has a modifier that makes it safe to use as a system-wide hotkey (not just ⇧).
    public var hasCommandLikeModifier: Bool {
        !modifiers.isDisjoint(with: [.command, .control, .option])
    }

    private static func storedName(_ modifier: Modifier) -> String {
        switch modifier {
        case .command: "cmd"
        case .shift: "shift"
        case .option: "opt"
        case .control: "ctrl"
        }
    }

    /// Normalises a settings value: parses and re-prints it; empty stays empty.
    public static func canonical(_ text: String) -> String? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return "" }
        return KeyShortcut(text)?.text
    }
}
