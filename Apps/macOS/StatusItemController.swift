import AppKit
import OSLog
import SwiftUI
import UpomoCore

private let log = Logger(subsystem: "dev.andples.upomo", category: "statusItem")

/// The menu bar item. Uses `NSStatusItem` (not `MenuBarExtra`) so the title can be coloured.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let controller: TimerController
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    init(
        controller: TimerController,
        sync: SyncService,
        openSettings: @escaping () -> Void,
        openStats: @escaping () -> Void,
        quit: @escaping () -> Void
    ) {
        self.controller = controller
        super.init()

        popover.behavior = .transient
        popover.delegate = self
        let hosting = NSHostingController(rootView: PopoverView(
            controller: controller,
            sync: sync,
            openSettings: { [weak self] in
                self?.popover.performClose(nil)
                openSettings()
            },
            openStats: { [weak self] in
                self?.popover.performClose(nil)
                openStats()
            },
            quit: quit
        ))
        // NSPopover takes its size from the content controller; make SwiftUI report it.
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }
        refresh()
    }

    /// The item's width while the popover is open. The popover is anchored to the item, so the
    /// item must not grow, shrink or move until it closes.
    private var lockedLength: CGFloat?

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller.tick()
            refresh()
            lockedLength = sender.frame.width
            statusItem.length = sender.frame.width
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            log.debug("popover shown: \(self.popover.isShown)")
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        lockedLength = nil
        statusItem.length = NSStatusItem.variableLength
        refresh()
    }

    /// Redraws the title, icon and colour from the current state.
    func refresh() {
        guard let button = statusItem.button else { return }
        var style = controller.indicator
        apply(style, to: button)
        // While the popover is open, text that no longer fits (e.g. the countdown appearing after
        // Start) waits until it closes; the icon and colour still update in place.
        if let lockedLength, style.showIcon, button.fittingSize.width > lockedLength + 0.5 {
            style.text = ""
            apply(style, to: button)
        }
        button.setAccessibilityLabel("upomo \(TimerDisplay.phaseName(controller.indicator.phase)) \(controller.indicator.text)")
    }

    private func apply(_ style: IndicatorStyle, to button: NSStatusBarButton) {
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
    let sync: SyncService
    let openSettings: () -> Void
    let openStats: () -> Void
    let quit: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            TimerControlsView(controller: controller)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Profile: \(controller.settings.name)")
                    if !sync.connectedPeers.isEmpty {
                        Label("Synced with \(sync.connectedPeers.joined(separator: ", "))", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer()
                Button("Stats…", action: openStats)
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
