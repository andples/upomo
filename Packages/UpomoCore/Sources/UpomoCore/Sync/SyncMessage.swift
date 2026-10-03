import Foundation

/// Everything a device shares: live state, active settings and history.
public struct SyncSnapshot: Codable, Equatable, Sendable {
    public var state: TimerState?
    public var settings: SyncedSettings?
    public var sessions: [Session]
    public var bypasses: [Bypass]

    public init(state: TimerState? = nil, settings: SyncedSettings? = nil, sessions: [Session] = [], bypasses: [Bypass] = []) {
        self.state = state
        self.settings = settings
        self.sessions = sessions
        self.bypasses = bypasses
    }

    public func merging(_ other: SyncSnapshot) -> SyncSnapshot {
        Merge.snapshots(self, other)
    }
}

public enum SyncMessageError: Error, Equatable {
    case unsupportedVersion(Int)
}

/// The envelope sent over a `SyncTransport`. A message may carry only part of a snapshot
/// (e.g. just the new state after an action); missing parts merge as no-ops.
public struct SyncMessage: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var senderID: String
    public var sentAt: Date
    public var snapshot: SyncSnapshot

    public init(senderID: String, sentAt: Date, snapshot: SyncSnapshot) {
        self.version = Self.currentVersion
        self.senderID = senderID
        self.sentAt = sentAt
        self.snapshot = snapshot
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> SyncMessage {
        struct Header: Decodable { var version: Int }
        let header = try JSONDecoder().decode(Header.self, from: data)
        guard header.version <= currentVersion else { throw SyncMessageError.unsupportedVersion(header.version) }
        return try JSONDecoder().decode(SyncMessage.self, from: data)
    }
}
