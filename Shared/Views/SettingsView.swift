import SwiftUI
import UniformTypeIdentifiers
import UpomoCore

/// Settings pages, named for what the user is trying to do.
enum SettingsPage: String, CaseIterable, Identifiable {
    case timer, alerts, controls, profiles, sync, blocking

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timer: "Timer"
        case .alerts: "Alerts"
        case .controls: "Controls"
        case .profiles: "Profiles"
        case .sync: "Sync"
        case .blocking: "App Blocking"
        }
    }

    var icon: String {
        switch self {
        case .timer: "timer"
        case .alerts: "bell.badge"
        case .controls: "keyboard"
        case .profiles: "person.crop.rectangle.stack"
        case .sync: "arrow.triangle.2.circlepath"
        case .blocking: "lock.iphone"
        }
    }

    var summary: String {
        switch self {
        case .timer: "Focus and break lengths, auto-start"
        case .alerts: "What happens when time's up"
        case .controls: "Stopping, menu bar, keyboard shortcuts"
        case .profiles: "Switch, import and export settings"
        case .sync: "Keep your Mac and iPhone in step"
        case .blocking: "Block distracting apps during focus"
        }
    }
}

/// Every setting of the active profile, plus profile management and JSON import/export,
/// split into pages: tabs on Mac, a list of pages on iPhone. Edits apply immediately and are saved.
struct SettingsView: View {
    let controller: TimerController
    var sync: SyncService?

    @State private var isImporting = false
    @State private var exportDocument: JSONDocument?
    @State private var exportFilename = ""
    @State private var confirmDelete = false
    @State private var query = ""
    /// The setting a search result jumped to; flashed and scrolled into view.
    @State private var highlight: String?
    @Environment(\.themeColors) private var theme
    #if os(macOS)
    @State private var selectedPage: SettingsPage = .timer
    @State private var resultIndex = 0
    @FocusState private var searchFocused: Bool
    #endif

    private var library: ProfileLibrary { controller.app.library }

    private var pages: [SettingsPage] {
        SettingsPage.allCases.filter { $0 != .sync || sync != nil }
    }

    var body: some View {
        pageList
            .alert(
                "Settings",
                isPresented: Binding(get: { controller.lastError != nil }, set: { if !$0 { controller.lastError = nil } }),
                actions: { Button("OK") {} },
                message: { Text(controller.lastError ?? "") }
            )
    }

    private var results: [SettingsSearchItem] {
        #if os(macOS)
        SettingsSearch.search(query, platform: .mac)
        #else
        SettingsSearch.search(query, platform: .iPhone)
        #endif
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    @ViewBuilder private var pageList: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(pages) { page in
                    PageTab(page: page, isSelected: !isSearching && selectedPage == page) { show(page) }
                }
            }
            .padding(.top, 10)
            searchField
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            if isSearching {
                searchResults
            } else {
                SettingsPageContainer(highlight: highlight) { pageForm(selectedPage) }
            }
        }
        .onAppear { searchFocused = true }
        .onChange(of: query) { resultIndex = 0 }
        .background(SettingsKeyHandler(handle: handleKey))
        #else
        List {
            if isSearching {
                Section {
                    ForEach(results) { item in
                        NavigationLink {
                            SettingsPageContainer(highlight: item.id) { pageForm(page(for: item)) }
                                .navigationTitle(page(for: item).title)
                        } label: {
                            SearchResultLabel(item: item, pageTitle: page(for: item).title)
                        }
                    }
                } footer: {
                    if results.isEmpty { Text("No settings match “\(query)”.") }
                }
            } else {
                Section {
                    ForEach(pages) { page in
                        NavigationLink {
                            pageForm(page).navigationTitle(page.title)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(page.title)
                                    Text(page.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: page.icon)
                            }
                        }
                    }
                } footer: {
                    Text("Settings belong to the profile “\(controller.settings.name)”.")
                }
            }
        }
        .searchable(text: $query, prompt: "Search settings")
        #endif
    }

    private func page(for item: SettingsSearchItem) -> SettingsPage {
        SettingsPage(rawValue: item.page) ?? .timer
    }

    #if os(macOS)
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search settings", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .tabFocusable()
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
    }

    private var searchResults: some View {
        let results = results
        return Group {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                Button { open(item) } label: {
                                    SearchResultLabel(item: item, pageTitle: page(for: item).title)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            index == resultIndex ? (theme?.accent ?? .accentColor).opacity(0.2) : .clear,
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )
                                        .contentShape(Rectangle())
                                }
                                .tabFocusable()
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: resultIndex) { proxy.scrollTo(resultIndex) }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func show(_ page: SettingsPage) {
        query = ""
        selectedPage = page
    }

    private func cyclePage(by step: Int) {
        guard let index = pages.firstIndex(of: selectedPage) else { return }
        selectedPage = pages[(index + step + pages.count) % pages.count]
    }

    private func open(_ item: SettingsSearchItem) {
        selectedPage = page(for: item)
        query = ""
        searchFocused = false
        highlight = item.id
        Task {
            try? await Task.sleep(for: .seconds(2))
            if highlight == item.id { highlight = nil }
        }
    }

    /// Settings-window keys. Returns `true` if the key was used.
    private func handleKey(_ key: SettingsKeyHandler.Key) -> Bool {
        switch key {
        case .left, .right:
            // While typing a search (or in another field), arrows move the caret.
            guard !isSearching, searchFocused || !SettingsKeyHandler.isEditingText else { return false }
            cyclePage(by: key == .left ? -1 : 1)
            return true
        case .up, .down:
            guard isSearching, !results.isEmpty else { return false }
            resultIndex = (resultIndex + (key == .up ? -1 : 1) + results.count) % results.count
            return true
        case .enter:
            guard isSearching, results.indices.contains(resultIndex) else { return false }
            open(results[resultIndex])
            return true
        case .escape:
            if isSearching { query = ""; return true }
            return false
        case .character(let text, let editingOtherText):
            // Type anywhere to search, unless another text field is being edited.
            guard !searchFocused, !editingOtherText else { return false }
            searchFocused = true
            query += text
            return true
        }
    }
    #endif

    @ViewBuilder private func pageForm(_ page: SettingsPage) -> some View {
        Form {
            switch page {
            case .timer:
                lengthsSection
                autoStartSection
                inactivitySection
            case .alerts:
                phaseEndSection
                idleNudgeSection
                liveActivitySection
            case .controls:
                stoppingSection
                #if os(macOS)
                appearanceSection
                menuBarSection
                shortcutsSection
                #endif
            case .profiles:
                profileSection
            case .sync:
                if let sync { SyncSettingsSection(sync: sync) }
            case .blocking:
                gatingSection
            }
        }
        .formStyle(.grouped)
        .modifier(ProfileFilePanels(page: page, isImporting: $isImporting, exportDocument: $exportDocument,
                                    exportFilename: exportFilename, onImport: importFile, onExportError: { error in
            controller.lastError = "Export failed: \(error.localizedDescription)"
        }))
    }

    // MARK: Timer

    private var lengthsSection: some View {
        Section {
            NumberStepper("Focus", value: binding(\.durations.workMin), range: 1...240, unit: "min")
                .settingAnchor("durations.workMin")
            NumberStepper("Short break", value: binding(\.durations.shortBreakMin), range: 1...120, unit: "min")
                .settingAnchor("durations.shortBreakMin")
            Toggle("Long breaks", isOn: binding(\.durations.longBreakEnabled))
                .tabFocusable()
                .settingAnchor("durations.longBreakEnabled")
            if controller.settings.durations.longBreakEnabled {
                NumberStepper("Long break", value: binding(\.durations.longBreakMin), range: 1...240, unit: "min")
                    .settingAnchor("durations.longBreakMin")
            }
            NumberStepper(
                controller.settings.durations.longBreakEnabled ? "Long break every" : "Cycle length",
                value: binding(\.durations.longBreakEvery),
                range: 1...12,
                unit: controller.settings.durations.longBreakEvery == 1 ? "focus block" : "focus blocks"
            )
            .settingAnchor("durations.longBreakEvery")
        } header: {
            Text("Focus & break lengths")
        }
    }

    private var autoStartSection: some View {
        Section {
            Toggle("Start breaks automatically", isOn: binding(\.autoStart.breaks))
                .tabFocusable()
                .settingAnchor("autoStart.breaks")
            Toggle("Start focus automatically", isOn: binding(\.autoStart.work))
                .tabFocusable()
                .settingAnchor("autoStart.work")
        } header: {
            Text("Starting the next phase")
        } footer: {
            Text("When off, the timer waits for you to press Start.")
        }
    }

    private var inactivitySection: some View {
        Section {
            #if os(macOS)
            // Only the Mac can tell you've stepped away (no keyboard or mouse input).
            Toggle("Pause when you step away", isOn: binding(\.idlePause.enabled))
                .tabFocusable()
                .settingAnchor("idlePause.enabled")
            if controller.settings.idlePause.enabled {
                NumberStepper("Pause after", value: binding(\.idlePause.afterMin), range: 1...120, unit: "min")
                    .settingAnchor("idlePause.afterMin")
                Toggle("Pause breaks too", isOn: binding(\.idlePause.duringBreaks))
                    .tabFocusable()
                    .settingAnchor("idlePause.duringBreaks")
                Toggle("Resume when you’re back", isOn: binding(\.idlePause.autoResume))
                    .tabFocusable()
                    .settingAnchor("idlePause.autoResume")
            }
            #endif
            Toggle("Reset after inactivity", isOn: binding(\.durations.resetAfterInactivity))
                .tabFocusable()
                .settingAnchor("durations.resetAfterInactivity")
            if controller.settings.durations.resetAfterInactivity {
                NumberStepper(
                    "Reset after",
                    value: Binding(
                        get: { controller.settings.durations.resetAfterMin / 60 },
                        set: { hours in controller.updateSettings { $0.durations.resetAfterMin = hours * 60 } }
                    ),
                    range: 0.5...24,
                    step: 0.5,
                    unit: "h"
                )
                .settingAnchor("durations.resetAfterMin")
            }
        } header: {
            Text("When you step away")
        } footer: {
            Text("Untouched for this long, the set starts over. Finished blocks still count.")
        }
    }

    // MARK: Alerts

    private var phaseEndSection: some View {
        Section {
            Toggle("Change colour", isOn: binding(\.phaseEnd.color))
                .tabFocusable()
                .settingAnchor("phaseEnd.color")
            if controller.settings.phaseEnd.color {
                ColorPicker("Colour", selection: binding(\.phaseEnd.highlightColor).asColor(fallback: .green), supportsOpacity: false)
                    .tabFocusable()
                    .settingAnchor("phaseEnd.highlightColor")
            }
            Picker("Sound", selection: binding(\.phaseEnd.sound)) {
                Text("None").tag(UpomoSettings.AlertSound.none)
                Text("Soft").tag(UpomoSettings.AlertSound.soft)
                Text("Standard").tag(UpomoSettings.AlertSound.standard)
            }
            .tabFocusable()
            .settingAnchor("phaseEnd.sound")
            Toggle("Haptic", isOn: binding(\.phaseEnd.haptic))
                .tabFocusable()
                .settingAnchor("phaseEnd.haptic")
            Toggle("Banner notification", isOn: binding(\.phaseEnd.banner))
                .tabFocusable()
                .settingAnchor("phaseEnd.banner")
        } header: {
            Text("When time's up")
        } footer: {
            Text("Sound and haptic play while upomo is open. Turn on the banner to be alerted when it isn't.")
        }
    }

    private var idleNudgeSection: some View {
        Section {
            ForEach(controller.settings.idleNudge.indices, id: \.self) { index in
                IdleNudgeStepEditor(step: stepBinding(index)) {
                    controller.updateSettings { $0.idleNudge.remove(at: index) }
                }
            }
            Button("Add Reminder") {
                let after = (controller.settings.idleNudge.map(\.afterMin).max() ?? 0) + 5
                controller.updateSettings { $0.idleNudge.append(.init(afterMin: after, type: .banner)) }
            }
            .tabFocusable()
            .settingAnchor("idleNudge")
        } header: {
            Text("If you don't start the next phase")
        } footer: {
            Text("Reminders run once, a set time after a phase ends. Repeating reminders keep going until you start.")
        }
    }

    private var liveActivitySection: some View {
        Section("On the Lock Screen") {
            Picker("iPhone Live Activity", selection: binding(\.display.liveActivity)) {
                Text("Always").tag(UpomoSettings.LiveActivityMode.always)
                Text("Only timers started on iPhone").tag(UpomoSettings.LiveActivityMode.startedOnThisDevice)
                Text("Off").tag(UpomoSettings.LiveActivityMode.off)
            }
            .tabFocusable()
            .settingAnchor("display.liveActivity")
        }
    }

    // MARK: Controls

    private var stoppingSection: some View {
        Section {
            Toggle("Confirm before stopping", isOn: binding(\.controls.confirmStop))
                .tabFocusable()
                .settingAnchor("controls.confirmStop")
        } header: {
            Text("Stopping")
        } footer: {
            Text("Stop ends the current block and resets the set. With confirmation on, it asks before resetting.")
        }
    }

    #if os(macOS)
    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: binding(\.display.theme)) {
                Text("Follow utheme").tag(UpomoSettings.Theme.utheme)
                Text("System").tag(UpomoSettings.Theme.system)
            }
            .tabFocusable()
            .settingAnchor("display.theme")
        }
    }

    private var menuBarSection: some View {
        Section("Menu bar") {
            Toggle("Show countdown", isOn: binding(\.display.showCountdown))
                .tabFocusable()
                .settingAnchor("display.showCountdown")
            if controller.settings.display.showCountdown {
                Toggle("Show seconds", isOn: binding(\.display.showSeconds))
                    .tabFocusable()
                    .settingAnchor("display.showSeconds")
                Toggle("Show phase icon", isOn: binding(\.display.showPhaseIcon))
                    .tabFocusable()
                    .settingAnchor("display.showPhaseIcon")
            }
        }
    }

    private var shortcutsSection: some View {
        Section {
            ShortcutRecorder(title: "Open timer menu (from any app)", value: binding(\.shortcuts.openMenu), systemWide: true)
                .settingAnchor("shortcuts.openMenu")
            ForEach(Self.inMenuShortcuts, id: \.name) { item in
                ShortcutRecorder(title: item.title, value: binding(item.keyPath), taken: inMenuShortcuts(except: item.name))
                    .settingAnchor("shortcuts.\(item.name)")
            }
        } header: {
            Text("Keyboard shortcuts")
        } footer: {
            Text("Click a shortcut, then press the keys. ⌫ removes it, ⎋ cancels. All but the first work only while the timer menu is open; Stop has no key while “hold to stop” is on.")
        }
    }

    private static let inMenuShortcuts: [(name: String, title: String, keyPath: WritableKeyPath<UpomoSettings, String>)] = [
        ("startPause", "Start / pause", \.shortcuts.startPause),
        ("skip", "Skip", \.shortcuts.skip),
        ("stop", "Stop", \.shortcuts.stop),
        ("openSettings", "Open settings", \.shortcuts.openSettings),
    ]

    private func inMenuShortcuts(except name: String) -> [String] {
        controller.settings.shortcuts.inMenu.filter { $0.name != name }.map(\.value)
    }
    #endif

    // MARK: Profiles

    private var profileSection: some View {
        Group {
            Section {
                Picker("Active profile", selection: Binding(
                    get: { library.activeID },
                    set: { id in controller.updateLibrary { $0.activate(id) } }
                )) {
                    ForEach(library.profiles) { profile in
                        Text(profile.settings.name).tag(profile.id)
                    }
                }
                .tabFocusable()
                .settingAnchor("profile.active")
                ProfileNameField(controller: controller)
                    .settingAnchor("profile.name")
            } header: {
                Text("Active profile")
            } footer: {
                Text("A profile is a full set of settings. Switch between them, e.g. for deep work or testing.")
            }

            Section("Manage") {
                Button("New Profile") {
                    var fresh = UpomoSettings.default
                    fresh.name = "Profile \(library.profiles.count + 1)"
                    controller.updateLibrary { $0.add(fresh, activate: true) }
                }
                .tabFocusable()
                .settingAnchor("profile.manage")
                Button("Duplicate “\(controller.settings.name)”") {
                    var copy = controller.settings
                    copy.name += " copy"
                    controller.updateLibrary { $0.add(copy, activate: true) }
                }
                .tabFocusable()
                Button("Delete “\(controller.settings.name)”…", role: .destructive) { confirmDelete = true }
                    .tabFocusable()
                    .disabled(library.profiles.count < 2)
                    .confirmationDialog("Delete “\(controller.settings.name)”?", isPresented: $confirmDelete) {
                        Button("Delete Profile", role: .destructive) {
                            let id = library.activeID
                            controller.updateLibrary { $0.remove(id) }
                        }
                    }
            }

            Section {
                Button("Import…") { isImporting = true }
                    .tabFocusable()
                    .settingAnchor("profile.import")
                Button("Export “\(controller.settings.name)”…") { export(all: false) }
                    .tabFocusable()
                    .settingAnchor("profile.export")
                Button("Export All Profiles…") { export(all: true) }
                    .tabFocusable()
            } header: {
                Text("Import & export")
            } footer: {
                Text("Files are versioned JSON (.upomo.json) you can share or keep as backups. Importing adds the profiles in the file.")
            }
        }
    }

    // MARK: App blocking

    private var gatingSection: some View {
        Section {
            Picker("Mode", selection: binding(\.gating.mode)) {
                Text("Nudge").tag(UpomoSettings.GatingMode.nudge)
                Text("Strict").tag(UpomoSettings.GatingMode.strict)
                Text("Strict + hold to stop").tag(UpomoSettings.GatingMode.strictHoldToStop)
            }
            .tabFocusable()
            .settingAnchor("gating.mode")
            NumberStepper("“Open for” time", value: binding(\.gating.bypassMinutes), range: 1...60, unit: "min")
                .settingAnchor("gating.bypassMinutes")
            NumberStepper("Hold to stop for", value: binding(\.gating.holdToStopSeconds), range: 0...60, unit: "s")
            .settingAnchor("gating.holdToStopSeconds")
            Picker("During breaks", selection: binding(\.gating.duringBreaks)) {
                Text("Off").tag(UpomoSettings.BreakGating.off)
                Text("Same apps").tag(UpomoSettings.BreakGating.sameList)
                Text("Separate list").tag(UpomoSettings.BreakGating.separateList)
            }
            .tabFocusable()
            .settingAnchor("gating.duringBreaks")
        } header: {
            Text("iPhone app blocking")
        } footer: {
            Text("Blocking apps on iPhone arrives in a later version. “Strict + hold to stop” already makes Stop a hold-to-confirm button.")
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
    /// Lets the settings window's key handler stand aside while a shortcut is recorded.
    @MainActor static var isRecording = false

    var body: some View {
        LabeledContent(title) {
            Button(recording ? "Press keys…" : (KeyShortcut(value)?.display ?? "None")) {
                recording ? stopRecording() : startRecording()
            }
            .tabFocusable()
            .font(.body.monospaced())
        }
        .onDisappear(perform: stopRecording)
    }

    private func startRecording() {
        recording = true
        Self.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) }
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        Self.isRecording = false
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

// MARK: - Search support

private struct SettingsHighlightKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// The setting a search jumped to, drawn highlighted.
    var settingsHighlight: String? {
        get { self[SettingsHighlightKey.self] }
        set { self[SettingsHighlightKey.self] = newValue }
    }
}

private struct SettingAnchor: ViewModifier {
    let id: String
    @Environment(\.settingsHighlight) private var highlight
    @Environment(\.themeColors) private var theme

    func body(content: Content) -> some View {
        HStack(spacing: 8) {
            content
            // Settings that need explaining get an ⓘ, with the text from the search catalog.
            if let item = SettingsSearch.item(id), let help = item.help {
                InfoButton(title: item.title, text: help)
            }
        }
        .id(id)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill((theme?.accent ?? .accentColor).opacity(highlight == id ? 0.22 : 0))
                .padding(-4)
                .animation(.easeOut(duration: 0.4), value: highlight)
        )
    }
}

extension View {
    /// Marks a settings row so search results can scroll to and highlight it, and adds an ⓘ
    /// explanation if the setting has one. `id` matches `SettingsSearch.catalog`.
    func settingAnchor(_ id: String) -> some View {
        modifier(SettingAnchor(id: id))
    }
}

/// Scrolls a settings page to the highlighted setting.
private struct SettingsPageContainer<Content: View>: View {
    let highlight: String?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            content
                .environment(\.settingsHighlight, highlight)
                .onAppear { scroll(proxy) }
                .onChange(of: highlight) { scroll(proxy) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let highlight else { return }
        DispatchQueue.main.async {
            withAnimation { proxy.scrollTo(highlight, anchor: .center) }
        }
    }
}

private struct SearchResultLabel: View {
    let item: SettingsSearchItem
    let pageTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
            Text("\(pageTitle) › \(item.section)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#if os(macOS)
/// A page button in the Mac settings window's tab bar.
private struct PageTab: View {
    let page: SettingsPage
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.themeColors) private var theme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: page.icon).font(.system(size: 17))
                Text(page.title).font(.caption)
            }
            .frame(width: 80, height: 46)
            .foregroundStyle(isSelected ? theme?.accent ?? .accentColor : .secondary)
            .background(isSelected ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .tabFocusable()
        .buttonStyle(.plain)
        .help(page.summary)
    }
}

/// Routes the settings window's arrow, return, escape and typing keys to `handle`.
/// Only active for the settings window, and never while a shortcut is being recorded.
private struct SettingsKeyHandler: View {
    enum Key: Equatable {
        case left, right, up, down, enter, escape
        case character(String, editingOtherText: Bool)
    }

    let handle: (Key) -> Bool
    @State private var monitor: Any?

    /// Whether a text field (other than search, which SwiftUI tracks) has keyboard focus.
    @MainActor static var isEditingText: Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }

    var body: some View {
        Color.clear
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    let press = Press(
                        window: event.window?.identifier?.rawValue,
                        keyCode: event.keyCode,
                        hasCommandLikeModifier: !event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                        characters: event.characters
                    )
                    let used = MainActor.assumeIsolated { route(press) }
                    return used ? nil : event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    /// The parts of a key event the handler needs (plain values, safe to hand to the main actor).
    private struct Press: Sendable {
        let window: String?
        let keyCode: UInt16
        let hasCommandLikeModifier: Bool
        let characters: String?
    }

    @MainActor private func route(_ event: Press) -> Bool {
        guard event.window == "settings", !ShortcutRecorder.isRecording, !event.hasCommandLikeModifier else { return false }
        switch event.keyCode {
        case 123: return handle(.left)
        case 124: return handle(.right)
        case 126: return handle(.up)
        case 125: return handle(.down)
        case 36, 76: return handle(.enter)
        case 53: return handle(.escape)
        case 48, 49, 51, 117: return false // tab, space, delete, forward delete keep their usual jobs
        default:
            guard let text = event.characters, !text.isEmpty,
                  text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return false }
            return handle(.character(text, editingOtherText: Self.isEditingText))
        }
    }
}
#endif

/// The file import/export panels, attached to the Profiles page where their buttons live.
private struct ProfileFilePanels: ViewModifier {
    let page: SettingsPage
    @Binding var isImporting: Bool
    @Binding var exportDocument: JSONDocument?
    let exportFilename: String
    let onImport: (Result<URL, Error>) -> Void
    let onExportError: (Error) -> Void

    func body(content: Content) -> some View {
        if page == .profiles {
            content
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json], onCompletion: onImport)
                .fileExporter(
                    isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                    document: exportDocument,
                    contentType: .json,
                    defaultFilename: exportFilename
                ) { result in
                    if case .failure(let error) = result { onExportError(error) }
                }
        } else {
            content
        }
    }
}

/// Device-local sync options (not exported with profiles).
private struct SyncSettingsSection: View {
    @Bindable var sync: SyncService
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            Toggle("Sync with nearby devices (experimental)", isOn: $sync.isEnabled)
                .tabFocusable()
                .settingAnchor("sync.enabled")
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
                        .tabFocusable()
                }
                .settingAnchor("sync.pairingCode")
                .onChange(of: sync.pairingCode, initial: true) {
                    if PairingCode.normalize(draft) != sync.pairingCode { draft = sync.pairingCode }
                }
                LabeledContent("Status", value: status)
            }
        } header: {
            Text("Sync with your other devices")
        } footer: {
            Text("Experimental: a pause or stop can occasionally be lost, and the code only keeps out casual connections. Enter the same code on your Mac and iPhone. They sync over Wi-Fi or Bluetooth, no internet needed. These options stay on this device and aren't part of profiles.")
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
                    .tabFocusable()
                    .labelsHidden()
                Picker("Nudge", selection: $step.type) {
                    Text("Colour").tag(UpomoSettings.NudgeType.color)
                    Text("Banner").tag(UpomoSettings.NudgeType.banner)
                }
                .tabFocusable()
                .fixedSize()
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .tabFocusable()
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove step")
            }
            NumberStepper("After", value: $step.afterMin, range: 0...240, step: 0.5, unit: "min")
            if step.type == .color {
                ColorPicker("Colour", selection: $step.color.asColor(), supportsOpacity: false)
                    .tabFocusable()
            } else {
                Toggle("Sound", isOn: $step.sound)
                    .tabFocusable()
            }
            Toggle("Repeat", isOn: $step.repeats)
                .tabFocusable()
            if step.repeats {
                NumberStepper("Every", value: $step.repeatEveryMin, range: 0.5...60, step: 0.5, unit: "min")
            }
        }
        .opacity(step.enabled ? 1 : 0.6)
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
