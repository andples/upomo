import SwiftUI
import UniformTypeIdentifiers
import UpomoCore

/// Every setting of the active profile, plus profile management and JSON import/export.
/// Edits apply immediately and are saved.
struct SettingsView: View {
    let controller: TimerController
    var sync: SyncService?

    @State private var isImporting = false
    @State private var exportDocument: JSONDocument?
    @State private var exportFilename = ""
    @State private var confirmDelete = false

    private var library: ProfileLibrary { controller.app.library }

    var body: some View {
        Form {
            profileSection
            timerSection
            phaseEndSection
            idleNudgeSection
            displaySection
            #if os(macOS)
            shortcutsSection
            #endif
            gatingSection
            if let sync {
                SyncSettingsSection(sync: sync)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            importFile(result)
        }
        .fileExporter(
            isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result { controller.lastError = "Export failed: \(error.localizedDescription)" }
        }
        .alert(
            "Settings",
            isPresented: Binding(get: { controller.lastError != nil }, set: { if !$0 { controller.lastError = nil } }),
            actions: { Button("OK") {} },
            message: { Text(controller.lastError ?? "") }
        )
    }

    // MARK: Sections

    private var profileSection: some View {
        Section {
            Picker("Active profile", selection: Binding(
                get: { library.activeID },
                set: { id in controller.updateLibrary { $0.activate(id) } }
            )) {
                ForEach(library.profiles) { profile in
                    Text(profile.settings.name).tag(profile.id)
                }
            }
            ProfileNameField(controller: controller)
            HStack {
                Button("New") {
                    var fresh = UpomoSettings.default
                    fresh.name = "Profile \(library.profiles.count + 1)"
                    controller.updateLibrary { $0.add(fresh, activate: true) }
                }
                Button("Duplicate") {
                    var copy = controller.settings
                    copy.name += " copy"
                    controller.updateLibrary { $0.add(copy, activate: true) }
                }
                Spacer()
                Button("Delete…", role: .destructive) { confirmDelete = true }
                    .disabled(library.profiles.count < 2)
            }
            .confirmationDialog("Delete “\(controller.settings.name)”?", isPresented: $confirmDelete) {
                Button("Delete Profile", role: .destructive) {
                    let id = library.activeID
                    controller.updateLibrary { $0.remove(id) }
                }
            }
            HStack {
                Button("Import…") { isImporting = true }
                Spacer()
                Button("Export Profile…") { export(all: false) }
                Button("Export All…") { export(all: true) }
            }
        } header: {
            Text("Profile")
        } footer: {
            Text("Files are versioned JSON (.upomo.json). Importing adds the profiles in the file.")
        }
    }

    private var timerSection: some View {
        Section("Timer") {
            MinutesStepper("Focus", value: binding(\.durations.workMin), range: 1...240, step: 1)
            MinutesStepper("Short break", value: binding(\.durations.shortBreakMin), range: 1...120, step: 1)
            Toggle("Long breaks", isOn: binding(\.durations.longBreakEnabled))
            if controller.settings.durations.longBreakEnabled {
                MinutesStepper("Long break", value: binding(\.durations.longBreakMin), range: 1...240, step: 1)
            }
            Stepper(
                "\(controller.settings.durations.longBreakEnabled ? "Long break" : "Cycle") every \(controller.settings.durations.longBreakEvery) focus blocks",
                value: binding(\.durations.longBreakEvery),
                in: 1...12
            )
            Toggle("Confirm before stopping", isOn: binding(\.controls.confirmStop))
            Toggle("Start breaks automatically", isOn: binding(\.autoStart.breaks))
            Toggle("Start focus automatically", isOn: binding(\.autoStart.work))
        }
    }

    private var phaseEndSection: some View {
        Section("When a phase ends") {
            Toggle("Change colour", isOn: binding(\.phaseEnd.color))
            if controller.settings.phaseEnd.color {
                ColorPicker("Colour", selection: binding(\.phaseEnd.highlightColor).asColor(fallback: .green), supportsOpacity: false)
            }
            Picker("Sound", selection: binding(\.phaseEnd.sound)) {
                Text("None").tag(UpomoSettings.AlertSound.none)
                Text("Soft").tag(UpomoSettings.AlertSound.soft)
                Text("Standard").tag(UpomoSettings.AlertSound.standard)
            }
            Toggle("Haptic", isOn: binding(\.phaseEnd.haptic))
            Toggle("Banner notification", isOn: binding(\.phaseEnd.banner))
        }
    }

    private var idleNudgeSection: some View {
        Section {
            ForEach(controller.settings.idleNudge.indices, id: \.self) { index in
                IdleNudgeStepEditor(step: stepBinding(index)) {
                    controller.updateSettings { $0.idleNudge.remove(at: index) }
                }
            }
            Button("Add Step") {
                let after = (controller.settings.idleNudge.map(\.afterMin).max() ?? 0) + 5
                controller.updateSettings { $0.idleNudge.append(.init(afterMin: after, type: .banner)) }
            }
        } header: {
            Text("If the next phase isn't started")
        } footer: {
            Text("Each step runs once, a set time after a phase ends. Repeating steps keep alerting until you start.")
        }
    }

    private var displaySection: some View {
        Section("Menu bar") {
            Toggle("Show countdown", isOn: binding(\.display.showCountdown))
            if controller.settings.display.showCountdown {
                Toggle("Show seconds", isOn: binding(\.display.showSeconds))
                Toggle("Show phase icon", isOn: binding(\.display.showPhaseIcon))
            }
        }
    }

    #if os(macOS)
    private var shortcutsSection: some View {
        let shortcuts = controller.settings.shortcuts
        return Section {
            ShortcutRecorder(title: "Open timer menu (from any app)", value: binding(\.shortcuts.openMenu), systemWide: true)
            ShortcutRecorder(
                title: "Start / pause", value: binding(\.shortcuts.startPause),
                taken: [shortcuts.skip, shortcuts.stop]
            )
            ShortcutRecorder(title: "Skip", value: binding(\.shortcuts.skip), taken: [shortcuts.startPause, shortcuts.stop])
            ShortcutRecorder(title: "Stop", value: binding(\.shortcuts.stop), taken: [shortcuts.startPause, shortcuts.skip])
        } header: {
            Text("Keyboard shortcuts")
        } footer: {
            Text("Click a shortcut, then press the keys. ⌫ removes it, ⎋ cancels. Start, skip and stop work only while the timer menu is open; stop has no key while “hold to stop” is on.")
        }
    }
    #endif

    private var gatingSection: some View {
        Section {
            Picker("Mode", selection: binding(\.gating.mode)) {
                Text("Nudge").tag(UpomoSettings.GatingMode.nudge)
                Text("Strict").tag(UpomoSettings.GatingMode.strict)
                Text("Strict + hold to stop").tag(UpomoSettings.GatingMode.strictHoldToStop)
            }
            MinutesStepper("“Open for” time", value: binding(\.gating.bypassMinutes), range: 1...60, step: 1)
            Stepper(
                "Hold to stop: \(Int(controller.settings.gating.holdToStopSeconds)) s",
                value: binding(\.gating.holdToStopSeconds),
                in: 0...60
            )
            Picker("During breaks", selection: binding(\.gating.duringBreaks)) {
                Text("Off").tag(UpomoSettings.BreakGating.off)
                Text("Same apps").tag(UpomoSettings.BreakGating.sameList)
                Text("Separate list").tag(UpomoSettings.BreakGating.separateList)
            }
        } header: {
            Text("Phone gating")
        } footer: {
            Text("App blocking on iPhone arrives in a later version. “Strict + hold to stop” already applies to the Stop button.")
        }
    }

    // MARK: Helpers

    private func binding<T>(_ keyPath: WritableKeyPath<UpomoSettings, T>) -> Binding<T> {
        Binding(
            get: { controller.settings[keyPath: keyPath] },
            set: { value in controller.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }

    /// Tolerates the index going stale while a deleted row animates out.
    private func stepBinding(_ index: Int) -> Binding<UpomoSettings.IdleNudgeStep> {
        Binding(
            get: {
                let steps = controller.settings.idleNudge
                return steps.indices.contains(index) ? steps[index] : .init(afterMin: 0, type: .color)
            },
            set: { step in
                controller.updateSettings { if $0.idleNudge.indices.contains(index) { $0.idleNudge[index] = step } }
            }
        )
    }

    private func export(all: Bool) {
        do {
            let data = all ? try controller.exportAllProfiles() : try controller.exportActiveProfile()
            exportFilename = all ? "upomo profiles.upomo" : "\(controller.settings.name).upomo"
            exportDocument = JSONDocument(data: data)
        } catch {
            controller.lastError = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try controller.importSettings(from: Data(contentsOf: url))
        } catch let SettingsIOError.invalid(problems) {
            controller.lastError = "That file has invalid settings:\n" + problems.joined(separator: "\n")
        } catch SettingsIOError.unsupportedVersion(let version) {
            controller.lastError = "That file is from a newer version of upomo (schema \(version))."
        } catch SettingsIOError.malformedJSON {
            controller.lastError = "That file isn't valid upomo settings JSON."
        } catch {
            controller.lastError = "Import failed: \(error.localizedDescription)"
        }
    }
}

#if os(macOS)
/// Records a shortcut from the next key press.
private struct ShortcutRecorder: View {
    let title: String
    @Binding var value: String
    /// System-wide shortcuts need ⌘, ⌃ or ⌥ so they don't swallow normal typing.
    var systemWide = false
    /// Other shortcuts in the same group, which this one can't duplicate.
    var taken: [String] = []

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(title) {
            Button(recording ? "Press keys…" : (KeyShortcut(value)?.display ?? "None")) {
                recording ? stopRecording() : startRecording()
            }
            .font(.body.monospaced())
        }
        .onDisappear(perform: stopRecording)
    }

    private func startRecording() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) }
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: Set<KeyShortcut.Modifier> = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }

        let named: [UInt16: String] = [
            49: "space", 36: "return", 48: "tab", 53: "escape", 51: "delete",
            126: "up", 125: "down", 123: "left", 124: "right",
        ]
        if modifiers.isEmpty, event.keyCode == 53 { return stopRecording() } // ⎋ cancels
        if modifiers.isEmpty, event.keyCode == 51 { // ⌫ clears
            value = ""
            return stopRecording()
        }
        let key = named[event.keyCode] ?? event.charactersIgnoringModifiers?.lowercased() ?? ""
        guard let shortcut = KeyShortcut(key: key, modifiers: modifiers).validated,
              !systemWide || shortcut.hasCommandLikeModifier,
              !taken.compactMap(KeyShortcut.init).contains(shortcut) else {
            NSSound.beep()
            return
        }
        value = shortcut.text
        stopRecording()
    }
}

private extension KeyShortcut {
    /// Round-trips through text so only shortcuts settings accept are recorded.
    var validated: KeyShortcut? { KeyShortcut(text) }
}
#endif

/// Device-local sync options (not exported with profiles).
private struct SyncSettingsSection: View {
    @Bindable var sync: SyncService
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            Toggle("Sync with nearby devices", isOn: $sync.isEnabled)
            if sync.isEnabled {
                HStack {
                    TextField("Pairing code", text: $draft)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        .keyboardType(.asciiCapable)
                        #endif
                        .focused($focused)
                        .onSubmit(commit)
                        .font(.body.monospaced())
                        // Save without needing return: once a full code is typed, on leaving the
                        // field, or when Settings closes.
                        .onChange(of: draft) {
                            if PairingCode.normalize(draft).count == PairingCode.length { commit() }
                        }
                        .onChange(of: focused) { if !focused { commit() } }
                        .onDisappear(perform: commit)
                    Button("Generate") {
                        draft = PairingCode.generate()
                        commit()
                    }
                }
                .onChange(of: sync.pairingCode, initial: true) {
                    if PairingCode.normalize(draft) != sync.pairingCode { draft = sync.pairingCode }
                }
                LabeledContent("Status", value: status)
            }
        } header: {
            Text("Sync (this device)")
        } footer: {
            Text("Enter the same code on your Mac and iPhone. They sync over Wi-Fi or Bluetooth, no internet needed. The code stays on this device and isn't exported.")
        }
    }

    private var status: String {
        if !PairingCode.isUsable(sync.pairingCode) { return "Set a code of 4+ letters or digits" }
        if !sync.connectedPeers.isEmpty { return "Connected to " + sync.connectedPeers.joined(separator: ", ") }
        return sync.isActive ? "Looking for devices…" : "Paused"
    }

    private func commit() {
        let code = PairingCode.normalize(draft)
        if draft != code { draft = code }
        if code != sync.pairingCode { sync.pairingCode = code }
    }
}

/// Renames the active profile on submit, so the name is never saved empty mid-edit.
private struct ProfileNameField: View {
    let controller: TimerController
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $draft)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { if !focused { commit() } }
            .onChange(of: controller.settings.name, initial: true) { draft = controller.settings.name }
    }

    private func commit() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            draft = controller.settings.name
        } else {
            controller.updateSettings { $0.name = name }
        }
    }
}

private struct IdleNudgeStepEditor: View {
    @Binding var step: UpomoSettings.IdleNudgeStep
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Enabled", isOn: $step.enabled)
                    .labelsHidden()
                Picker("Nudge", selection: $step.type) {
                    Text("Colour").tag(UpomoSettings.NudgeType.color)
                    Text("Banner").tag(UpomoSettings.NudgeType.banner)
                }
                .fixedSize()
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove step")
            }
            MinutesStepper("After", value: $step.afterMin, range: 0...240, step: 0.5)
            if step.type == .color {
                ColorPicker("Colour", selection: $step.color.asColor(), supportsOpacity: false)
            } else {
                Toggle("Sound", isOn: $step.sound)
            }
            Toggle("Repeat", isOn: $step.repeats)
            if step.repeats {
                MinutesStepper("Every", value: $step.repeatEveryMin, range: 0.5...60, step: 0.5)
            }
        }
        .opacity(step.enabled ? 1 : 0.6)
    }
}

/// A stepper labelled with a duration in minutes (seconds below one minute).
struct MinutesStepper: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    init(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
    }

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            LabeledContent(title, value: Self.format(value))
        }
    }

    static func format(_ minutes: Double) -> String {
        if minutes < 1 { return "\(Int((minutes * 60).rounded())) s" }
        if minutes == minutes.rounded() { return "\(Int(minutes)) min" }
        return String(format: "%.1f min", minutes)
    }
}

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
