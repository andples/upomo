import Carbon.HIToolbox
import Foundation
import OSLog
import UpomoCore

private let log = Logger(subsystem: "dev.andples.upomo", category: "hotkey")

/// A system-wide hotkey via Carbon's `RegisterEventHotKey`, which works in the sandbox and needs
/// no Accessibility permission. Holds at most one registration; `register` replaces it.
///
/// Carbon hotkeys are physical keys, so the key for a character is looked up in the current
/// keyboard layout (Colemak, Dvorak, AZERTY…) and re-registered when the layout changes.
@MainActor
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var registered: (shortcut: KeyShortcut, keyCode: UInt32)?
    private var requested = ""
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        installHandler()
        // Switching keyboard layout moves letters to other physical keys.
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.register(self.requested)
            }
        }
    }

    /// Registers `text` (e.g. `cmd+shift+p`); empty or unusable text just unregisters.
    /// Returns `false` if the shortcut couldn't be registered (e.g. another app owns it).
    @discardableResult
    func register(_ text: String) -> Bool {
        requested = text
        let shortcut = KeyShortcut(text)
        let keyCode = shortcut.flatMap { Self.keyCode(for: $0.key, command: $0.modifiers.contains(.command)) }
        if let registered, let shortcut, let keyCode, registered == (shortcut, keyCode) { return true }
        unregister()
        guard let shortcut, shortcut.hasCommandLikeModifier, let keyCode else {
            return text.isEmpty
        }
        let id = EventHotKeyID(signature: OSType(0x7570_6F6D), id: 1) // "upom"
        let status = RegisterEventHotKey(keyCode, Self.carbonModifiers(shortcut.modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            log.error("couldn't register \(shortcut.text, privacy: .public): \(status)")
            return false
        }
        registered = (shortcut, keyCode)
        log.info("registered \(shortcut.text, privacy: .public) on key code \(keyCode)")
        return true
    }

    private func unregister() {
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

    /// The physical key that types `key` in the current layout. Named keys (space, arrows…) don't
    /// move between layouts; characters are looked up in the layout, falling back to ANSI positions.
    static func keyCode(for key: String, command: Bool) -> UInt32? {
        if let named = namedKeyCodes[key] { return UInt32(named) }
        // Some layouts ("… – QWERTY ⌘") switch to QWERTY while ⌘ is held, so check with ⌘ first.
        if command, let code = layoutKeyCode(for: key, modifierState: UInt32(cmdKey >> 8) & 0xFF) { return code }
        if let code = layoutKeyCode(for: key, modifierState: 0) { return code }
        return ansiKeyCodes[key].map(UInt32.init)
    }

    /// Scans the current ASCII-capable layout for the key that produces `key`. Lower key codes win,
    /// so the main row beats the numeric keypad.
    static func layoutKeyCode(for key: String, modifierState: UInt32) -> UInt32? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> UInt32? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for code in 0..<128 {
                var deadKeyState: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDown), modifierState, UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
                )
                if status == noErr, length > 0, String(utf16CodeUnits: chars, count: length).lowercased() == key {
                    return UInt32(code)
                }
            }
            return nil
        }
    }

    private static let namedKeyCodes: [String: Int] = [
        "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape,
        "delete": kVK_Delete, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow,
        "right": kVK_RightArrow,
    ]

    /// US ANSI positions, used only if the layout has no key for the character.
    private static let ansiKeyCodes: [String: Int] = {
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
        ]
        return codes
    }()
}
