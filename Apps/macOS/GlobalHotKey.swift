import Carbon.HIToolbox
import OSLog
import UpomoCore

private let log = Logger(subsystem: "dev.andples.upomo", category: "hotkey")

/// A system-wide hotkey via Carbon's `RegisterEventHotKey`, which works in the sandbox and needs
/// no Accessibility permission. Holds at most one registration; `register` replaces it.
@MainActor
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var registered: KeyShortcut?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        installHandler()
    }

    /// Registers `text` (e.g. `cmd+shift+p`); empty or unusable text just unregisters.
    /// Returns `false` if the shortcut couldn't be registered (e.g. another app owns it).
    @discardableResult
    func register(_ text: String) -> Bool {
        let shortcut = KeyShortcut(text)
        guard shortcut != registered else { return true }
        unregister()
        guard let shortcut, shortcut.hasCommandLikeModifier, let keyCode = Self.keyCode(for: shortcut.key) else {
            return text.isEmpty
        }
        let id = EventHotKeyID(signature: OSType(0x7570_6F6D), id: 1) // "upom"
        let status = RegisterEventHotKey(keyCode, Self.carbonModifiers(shortcut.modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            log.error("couldn't register \(shortcut.text, privacy: .public): \(status)")
            return false
        }
        registered = shortcut
        return true
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        registered = nil
    }

    private func installHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon delivers application-target events on the main thread.
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, context, &handlerRef)
    }

    private static func carbonModifiers(_ modifiers: Set<KeyShortcut.Modifier>) -> UInt32 {
        var flags = 0
        if modifiers.contains(.command) { flags |= cmdKey }
        if modifiers.contains(.shift) { flags |= shiftKey }
        if modifiers.contains(.option) { flags |= optionKey }
        if modifiers.contains(.control) { flags |= controlKey }
        return UInt32(flags)
    }

    /// Virtual key codes (ANSI layout positions) for the keys `KeyShortcut` allows.
    static func keyCode(for key: String) -> UInt32? {
        let codes: [String: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
            "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma,
            ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, "`": kVK_ANSI_Grave,
            "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape,
            "delete": kVK_Delete, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow,
            "right": kVK_RightArrow,
        ]
        return codes[key].map(UInt32.init)
    }
}
