import AppKit
import SwiftUI
import UpomoCore

/// The menu bar item. Uses `NSStatusItem` (not `MenuBarExtra`) so the title can be coloured.
@MainActor
final class StatusItemController: NSObject {
    private let controller: TimerController
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    init(controller: TimerController, openSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        self.controller = controller
        super.init()

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: PopoverView(
            controller: controller,
            openSettings: { [weak self] in
                self?.popover.performClose(nil)
                openSettings()
            },
            quit: quit
        ))

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }
        refresh()
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller.tick()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Redraws the title, icon and colour from the current state.
    func refresh() {
        guard let button = statusItem.button else { return }
        let style = controller.indicator
        let color: NSColor? = style.color.flatMap(NSColor.init(hex:)) ?? (style.dimmed ? .secondaryLabelColor : nil)

        if style.showIcon {
            let image = NSImage(systemSymbolName: Self.symbol(for: style.phase), accessibilityDescription: "upomo")
            image?.isTemplate = color == nil
            button.image = color.flatMap { image?.withSymbolConfiguration(.init(paletteColors: [$0])) } ?? image
        } else {
            button.image = nil
        }

        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
        ]
        if let color { attributes[.foregroundColor] = color }
        let text = style.text.isEmpty || !style.showIcon ? style.text : " " + style.text
        button.attributedTitle = NSAttributedString(string: text, attributes: attributes)
        button.setAccessibilityLabel("upomo \(TimerDisplay.phaseName(style.phase)) \(style.text)")
    }

    private static func symbol(for phase: Phase) -> String {
        switch phase {
        case .work: "timer"
        case .shortBreak, .longBreak: "cup.and.saucer"
        }
    }
}

/// Popover content: the shared timer controls plus Mac-only actions.
private struct PopoverView: View {
    let controller: TimerController
    let openSettings: () -> Void
    let quit: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            TimerControlsView(controller: controller)
            Divider()
            HStack {
                Text("Profile: \(controller.settings.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Settings…", action: openSettings)
                    .keyboardShortcut(",")
                Button("Quit", action: quit)
                    .keyboardShortcut("q")
            }
            .controlSize(.small)
        }
        .padding(20)
        .frame(width: 300)
    }
}
