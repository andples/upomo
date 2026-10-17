import Foundation

public enum SettingsIOError: Error, Equatable {
    case malformedJSON(String)
    case unsupportedVersion(Int)
    case invalid([String])
}

/// The result of importing a `.upomo.json` file, which holds either one profile or a whole library.
public enum SettingsImport: Equatable, Sendable {
    case profile(Settings)
    case library(ProfileLibrary)
}

/// Versioned JSON export/import of settings.
public enum SettingsIO {
    public static let fileExtension = "upomo.json"

    public typealias Migration = @Sendable ([String: Any]) -> [String: Any]

    /// Migrations keyed by the version they upgrade *from*. Each must produce version `from + 1`.
    public static let migrations: [Int: Migration] = [:]

    // MARK: Export

    public static func export(_ settings: Settings) throws -> Data {
        try encoder.encode(settings)
    }

    public static func export(_ library: ProfileLibrary) throws -> Data {
        try encoder.encode(library)
    }

    // MARK: Import

    /// Imports a file holding either a single profile or a library.
    public static func importFile(_ data: Data) throws -> SettingsImport {
        let object = try jsonObject(data)
        if object["profiles"] != nil {
            return .library(try decodeLibrary(object))
        }
        return .profile(try decodeSettings(object))
    }

    public static func importSettings(_ data: Data) throws -> Settings {
        try decodeSettings(try jsonObject(data))
    }

    public static func importLibrary(_ data: Data) throws -> ProfileLibrary {
        try decodeLibrary(try jsonObject(data))
    }

    // MARK: Migration

    /// Upgrades a settings JSON object to `target`. A missing `schemaVersion` is treated as version 1.
    public static func migrate(
        _ object: [String: Any],
        to target: Int = Settings.currentSchemaVersion,
        using migrations: [Int: Migration] = migrations
    ) throws -> [String: Any] {
        var object = object
        var version = (object["schemaVersion"] as? Int) ?? 1
        guard version <= target else { throw SettingsIOError.unsupportedVersion(version) }
        while version < target {
            guard let step = migrations[version] else { throw SettingsIOError.unsupportedVersion(version) }
            object = step(object)
            version += 1
            object["schemaVersion"] = version
        }
        return object
    }

    // MARK: Validation

    /// Human-readable problems with the settings; empty when valid.
    public static func validate(_ settings: Settings) -> [String] {
        var problems: [String] = []
        let maxMinutes = 24.0 * 60

        if settings.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("name must not be empty")
        }
        let d = settings.durations
        for (key, value) in [("workMin", d.workMin), ("shortBreakMin", d.shortBreakMin), ("longBreakMin", d.longBreakMin)]
        where !(value > 0 && value <= maxMinutes) {
            problems.append("durations.\(key) must be between 0 and \(Int(maxMinutes)) minutes")
        }
        if !(d.resetAfterMin >= 10 && d.resetAfterMin <= maxMinutes) {
            problems.append("durations.resetAfterMin must be between 10 and \(Int(maxMinutes)) minutes")
        }
        if d.longBreakEvery < 1 {
            problems.append("durations.longBreakEvery must be at least 1")
        }
        for (i, step) in settings.idleNudge.enumerated() {
            if !(step.afterMin >= 0 && step.afterMin <= maxMinutes) {
                problems.append("idleNudge[\(i)].afterMin must be between 0 and \(Int(maxMinutes))")
            }
            if step.repeats && !(step.repeatEveryMin > 0) {
                problems.append("idleNudge[\(i)].repeatEveryMin must be greater than 0")
            }
            if !isHexColor(step.color) {
                problems.append("idleNudge[\(i)].color must be a hex colour like #FFD60A")
            }
        }
        if !isHexColor(settings.phaseEnd.highlightColor) {
            problems.append("phaseEnd.highlightColor must be a hex colour like #30D158")
        }
        let shortcuts = settings.shortcuts
        for (name, value) in [("openMenu", shortcuts.openMenu)] + shortcuts.inMenu where !value.isEmpty {
            if KeyShortcut(value) == nil {
                problems.append("shortcuts.\(name) isn't a shortcut like \"opt+ctrl+p\" or \"p\"")
            }
        }
        if let open = KeyShortcut(shortcuts.openMenu), !open.hasCommandLikeModifier {
            problems.append("shortcuts.openMenu needs cmd, ctrl or opt (it works in every app)")
        }
        let parsed = shortcuts.inMenu.compactMap { item in KeyShortcut(item.value).map { (item.name, $0) } }
        for (i, a) in parsed.enumerated() {
            for b in parsed[(i + 1)...] where a.1 == b.1 {
                problems.append("shortcuts.\(b.0) is the same key as shortcuts.\(a.0)")
            }
        }
        if !(settings.idlePause.afterMin >= 1 && settings.idlePause.afterMin <= 120) {
            problems.append("idlePause.afterMin must be between 1 and 120 minutes")
        }
        let g = settings.gating
        if !(g.bypassMinutes > 0 && g.bypassMinutes <= 60) {
            problems.append("gating.bypassMinutes must be between 0 and 60")
        }
        if !(g.holdToStopSeconds >= 0 && g.holdToStopSeconds <= 60) {
            problems.append("gating.holdToStopSeconds must be between 0 and 60")
        }
        return problems
    }

    static func isHexColor(_ string: String) -> Bool {
        guard string.first == "#" else { return false }
        let digits = string.dropFirst()
        return (digits.count == 6 || digits.count == 8) && digits.allSatisfy(\.isHexDigit)
    }

    // MARK: Internals

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SettingsIOError.malformedJSON(error.localizedDescription)
        }
        guard let object = parsed as? [String: Any] else {
            throw SettingsIOError.malformedJSON("top level must be an object")
        }
        return object
    }

    private static func decodeSettings(_ object: [String: Any]) throws -> Settings {
        let settings: Settings = try decode(try migrate(object))
        let problems = validate(settings)
        guard problems.isEmpty else { throw SettingsIOError.invalid(problems) }
        return settings
    }

    private static func decodeLibrary(_ object: [String: Any]) throws -> ProfileLibrary {
        guard let rawProfiles = object["profiles"] as? [[String: Any]], !rawProfiles.isEmpty else {
            throw SettingsIOError.invalid(["profiles must be a non-empty array"])
        }
        var profiles: [Profile] = []
        var problems: [String] = []
        for (i, raw) in rawProfiles.enumerated() {
            guard let rawSettings = raw["settings"] as? [String: Any] else {
                problems.append("profiles[\(i)].settings is missing")
                continue
            }
            let settings: Settings = try decode(try migrate(rawSettings))
            problems += validate(settings).map { "profiles[\(i)].\($0)" }
            var id = (raw["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
            if profiles.contains(where: { $0.id == id }) { id = UUID() }
            profiles.append(Profile(id: id, settings: settings))
        }
        guard problems.isEmpty else { throw SettingsIOError.invalid(problems) }
        let activeID = (object["activeID"] as? String).flatMap(UUID.init(uuidString:))
        return ProfileLibrary(profiles: profiles, activeID: activeID)
    }

    private static func decode<T: Decodable>(_ object: [String: Any]) throws -> T {
        do {
            let data = try JSONSerialization.data(withJSONObject: object)
            return try JSONDecoder().decode(T.self, from: data)
        } catch let error as DecodingError {
            throw SettingsIOError.invalid([describe(error)])
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }
                .joined().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        switch error {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c):
            return "\(path(c)): \(c.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}
