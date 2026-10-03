import Foundation

/// Live values that sync with "most recent action wins".
public protocol LastWriterWins {
    var updatedAt: Date { get }
    /// Device ID of the writer; breaks ties when two writes share a timestamp.
    var updatedBy: String { get }
}

extension TimerState: LastWriterWins {}

/// When and where the active profile (or its settings) last changed.
public struct SyncStamp: Codable, Equatable, Sendable, LastWriterWins {
    public var updatedAt: Date
    public var updatedBy: String

    public init(updatedAt: Date, updatedBy: String) {
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
    }
}

/// The active settings profile as synced between devices.
public struct SyncedSettings: Codable, Equatable, Sendable, LastWriterWins {
    /// The profile's ID on the sending device; receivers match it by ID, then by name.
    public var profileID: UUID
    public var settings: Settings
    public var updatedAt: Date
    public var updatedBy: String

    public init(profileID: UUID, settings: Settings, updatedAt: Date, updatedBy: String) {
        self.profileID = profileID
        self.settings = settings
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
    }
}

/// Merge rules. All merges are commutative, associative and idempotent, so devices converge
/// whatever order messages arrive in.
public enum Merge {
    /// The later write wins; on equal timestamps the greater device ID wins.
    public static func lww<T: LastWriterWins>(_ a: T, _ b: T) -> T {
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt ? a : b }
        return a.updatedBy >= b.updatedBy ? a : b
    }

    public static func lww<T: LastWriterWins>(_ a: T?, _ b: T?) -> T? {
        switch (a, b) {
        case let (a?, b?): lww(a, b)
        case let (a?, nil): a
        case let (nil, b): b
        }
    }

    /// Union by ID, sorted by start. History is append-only, so nothing is lost.
    ///
    /// If both devices recorded the same block differently (e.g. skipped on one, finished on the
    /// other while offline), the record that ended first wins, then the smaller device ID.
    public static func sessions(_ a: [Session], _ b: [Session]) -> [Session] {
        union(a, b, prefer: { x, y in
            x.endedAt != y.endedAt ? x.endedAt < y.endedAt : x.deviceID <= y.deviceID
        }).sorted { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }
    }

    public static func bypasses(_ a: [Bypass], _ b: [Bypass]) -> [Bypass] {
        union(a, b, prefer: { x, y in x.deviceID <= y.deviceID })
            .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
    }

    public static func snapshots(_ a: SyncSnapshot, _ b: SyncSnapshot) -> SyncSnapshot {
        SyncSnapshot(
            state: lww(a.state, b.state),
            settings: lww(a.settings, b.settings),
            sessions: sessions(a.sessions, b.sessions),
            bypasses: bypasses(a.bypasses, b.bypasses)
        )
    }

    private static func union<T: Identifiable>(_ a: [T], _ b: [T], prefer: (T, T) -> Bool) -> [T] {
        var byID: [T.ID: T] = [:]
        for item in a + b {
            if let existing = byID[item.id], !prefer(item, existing) { continue }
            byID[item.id] = item
        }
        return Array(byID.values)
    }
}
