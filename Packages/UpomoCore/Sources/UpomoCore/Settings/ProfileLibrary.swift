import Foundation

public struct Profile: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var settings: Settings

    public init(id: UUID = UUID(), settings: Settings) {
        self.id = id
        self.settings = settings
    }
}

/// Several named settings profiles, one of which is active. The active profile syncs between devices.
///
/// Only `Encodable`: load libraries with `SettingsIO.importLibrary`, which migrates and validates them.
public struct ProfileLibrary: Encodable, Equatable, Sendable {
    public var schemaVersion: Int
    public private(set) var profiles: [Profile]
    public private(set) var activeID: UUID

    public init(profiles: [Profile], activeID: UUID? = nil) {
        precondition(!profiles.isEmpty, "A library needs at least one profile")
        self.schemaVersion = Settings.currentSchemaVersion
        self.profiles = profiles
        self.activeID = activeID.flatMap { id in profiles.contains { $0.id == id } ? id : nil } ?? profiles[0].id
    }

    public static func makeDefault() -> ProfileLibrary {
        ProfileLibrary(profiles: [Profile(settings: .default)])
    }

    public var active: Settings {
        get { profiles.first { $0.id == activeID }!.settings }
        set { update(activeID, settings: newValue) }
    }

    @discardableResult
    public mutating func add(_ settings: Settings, activate: Bool = false) -> UUID {
        let profile = Profile(settings: settings)
        profiles.append(profile)
        if activate { activeID = profile.id }
        return profile.id
    }

    public mutating func activate(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeID = id
    }

    public mutating func update(_ id: UUID, settings: Settings) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].settings = settings
    }

    /// Stores a profile received from another device and activates it: updates the profile with the
    /// same ID, else the one with the same name, else adds it.
    public mutating func upsert(_ profile: Profile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id })
            ?? profiles.firstIndex(where: { $0.settings.name == profile.settings.name }) {
            profiles[index].settings = profile.settings
            activeID = profiles[index].id
        } else {
            let id = profiles.contains { $0.id == profile.id } ? UUID() : profile.id
            profiles.append(Profile(id: id, settings: profile.settings))
            activeID = id
        }
    }

    /// Removes a profile. The last remaining profile cannot be removed; removing the active one activates the first.
    public mutating func remove(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        if activeID == id { activeID = profiles[0].id }
    }
}
