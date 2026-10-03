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

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller.tick()
            // Freeze the item's width first: the popover is anchored to it, so a title that grows or
            // shrinks (e.g. "5:00" → "25:00") would otherwise slide the popover sideways.
            statusItem.length = stableLength()
            refresh()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            log.debug("popover shown: \(self.popover.isShown)")
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem.length = NSStatusItem.variableLength
    }

    /// Width of the item showing the widest clock for the current display settings.
    private func stableLength() -> CGFloat {
        guard let button = statusItem.button else { return NSStatusItem.variableLength }
        let display = controller.settings.display
        let template = display.showSeconds ? "88:88" : "88m"
        let saved = (button.image, button.attributedTitle)
        apply(IndicatorStyle(text: template, phase: .work, showIcon: display.showPhaseIcon), to: button)
        let width = max(button.fittingSize.width, button.frame.width)
        (button.image, button.attributedTitle) = saved
        return ceil(width)
    }

    /// Redraws the title, icon and colour from the current state.
    func refresh() {
        guard let button = statusItem.button else { return }
        let style = controller.indicator
        apply(style, to: button)
        button.setAccessibilityLabel("upomo \(TimerDisplay.phaseName(style.phase)) \(style.text)")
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
