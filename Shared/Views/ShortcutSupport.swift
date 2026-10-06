import SwiftUI
import UpomoCore

extension KeyShortcut {
    /// The SwiftUI equivalent, for `.keyboardShortcut`.
    var swiftUI: KeyboardShortcut? {
        let equivalent: KeyEquivalent
        switch key {
        case "space": equivalent = .space
        case "return": equivalent = .return
        case "tab": equivalent = .tab
        case "escape": equivalent = .escape
        case "delete": equivalent = .delete
        case "up": equivalent = .upArrow
        case "down": equivalent = .downArrow
        case "left": equivalent = .leftArrow
        case "right": equivalent = .rightArrow
        default:
            guard let character = key.first else { return nil }
            equivalent = KeyEquivalent(character)
        }
        var eventModifiers: EventModifiers = []
        if modifiers.contains(.command) { eventModifiers.insert(.command) }
        if modifiers.contains(.shift) { eventModifiers.insert(.shift) }
        if modifiers.contains(.option) { eventModifiers.insert(.option) }
        if modifiers.contains(.control) { eventModifiers.insert(.control) }
        return KeyboardShortcut(equivalent, modifiers: eventModifiers)
    }
}

extension View {
    /// Binds a settings shortcut (e.g. `"p"`) to this button and adds it to the tooltip.
    /// An empty or invalid setting binds nothing.
    func settingsShortcut(_ text: String, help: String) -> some View {
        let shortcut = KeyShortcut(text)
        return keyboardShortcut(shortcut?.swiftUI)
            .help(shortcut.map { "\(help) (\($0.display))" } ?? help)
    }
}

extension View {
    /// Puts a button, toggle or menu in the Tab order on Mac even when the system "Keyboard
    /// navigation" setting is off (by default macOS only tabs between text fields). Space activates it.
    @ViewBuilder func tabFocusable() -> some View {
        #if os(macOS)
        focusable(interactions: .activate)
        #else
        self
        #endif
    }
}
