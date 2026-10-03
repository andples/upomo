import Foundation

/// Persists `AppState` as JSON files in one directory (Application Support on device).
///
/// - `profiles.upomo.json`: the profile library, in the same format as export.
/// - `timer.json`: the live timer state.
/// - `history.json`: sessions and bypasses (append-only, merged on sync).
/// - `sync.json`: when the active profile last changed, for sync.
///
/// Loading never fails: a missing file gives defaults, and an unreadable one is moved aside to
/// `<name>.corrupt-<timestamp>` so nothing is silently overwritten.
public struct FileStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/upomo` (inside the sandbox container when sandboxed).
    public static func applicationSupport() throws -> FileStore {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return FileStore(directory: base.appendingPathComponent("upomo", isDirectory: true))
    }

    struct History: Codable {
        var sessions: [Session]
        var bypasses: [Bypass]
    }

    var libraryURL: URL { directory.appendingPathComponent("profiles.\(SettingsIO.fileExtension)") }
    var timerURL: URL { directory.appendingPathComponent("timer.json") }
    var historyURL: URL { directory.appendingPathComponent("history.json") }
    var syncURL: URL { directory.appendingPathComponent("sync.json") }

    // MARK: Load

    public func load(deviceID: String, now: Date) -> AppState {
        let library = read(libraryURL) { try SettingsIO.importLibrary($0) } ?? .makeDefault()
        let timer = read(timerURL) { try JSONDecoder().decode(TimerState.self, from: $0) }
        let history = read(historyURL) { try JSONDecoder().decode(History.self, from: $0) }
        let stamp = read(syncURL) { try JSONDecoder().decode(SyncStamp.self, from: $0) }
        return AppState(
            library: library,
            timer: timer,
            sessions: history?.sessions ?? [],
            bypasses: history?.bypasses ?? [],
            settingsStamp: stamp,
            deviceID: deviceID,
            now: now
        )
    }

    // MARK: Save

    public func save(_ state: AppState, changes: AppState.Changes) throws {
        guard !changes.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if changes.contains(.library) {
            try SettingsIO.export(state.library).write(to: libraryURL, options: .atomic)
            try JSONEncoder().encode(state.settingsStamp).write(to: syncURL, options: .atomic)
        }
        if changes.contains(.timer) {
            try JSONEncoder().encode(state.timer).write(to: timerURL, options: .atomic)
        }
        if changes.contains(.history) {
            let history = History(sessions: state.sessions, bypasses: state.bypasses)
            try JSONEncoder().encode(history).write(to: historyURL, options: .atomic)
        }
    }

    public func saveAll(_ state: AppState) throws {
        try save(state, changes: [.library, .timer, .history])
    }

    // MARK: Helpers

    private func read<T>(_ url: URL, _ decode: (Data) throws -> T) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try decode(data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = url.appendingPathExtension("corrupt-\(stamp)")
            try? FileManager.default.moveItem(at: url, to: aside)
            return nil
        }
    }
}
