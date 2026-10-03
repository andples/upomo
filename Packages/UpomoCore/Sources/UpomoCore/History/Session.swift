import Foundation

/// One finished block (work or break). History is append-only: sessions are never edited.
public struct Session: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var phase: Phase
    public var startedAt: Date
    public var endedAt: Date
    public var plannedDuration: TimeInterval
    /// Time spent in the phase, excluding pauses.
    public var activeDuration: TimeInterval
    /// `true` if the phase ran to its end; `false` if skipped or stopped early.
    public var completed: Bool
    public var deviceID: String

    public init(
        id: UUID = UUID(),
        phase: Phase,
        startedAt: Date,
        endedAt: Date,
        plannedDuration: TimeInterval,
        activeDuration: TimeInterval,
        completed: Bool,
        deviceID: String
    ) {
        self.id = id
        self.phase = phase
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedDuration = plannedDuration
        self.activeDuration = activeDuration
        self.completed = completed
        self.deviceID = deviceID
    }

    /// A completed work block, i.e. one pomodoro.
    public var isPomodoro: Bool { phase == .work && completed }

    /// A stable ID for the block that started at `startedAt`.
    ///
    /// Both devices record the same block when it ends (they share the timer state), so the ID is
    /// derived from the block rather than random. That way merging histories never double-counts.
    public static func blockID(phase: Phase, startedAt: Date) -> UUID {
        let millis = UInt64(bitPattern: Int64((startedAt.timeIntervalSince1970 * 1000).rounded()))
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8(truncatingIfNeeded: millis >> (56 - 8 * UInt64(i)))
        }
        bytes[8] = 0x80 // RFC 4122 variant
        bytes[9] = UInt8(Phase.allCases.firstIndex(of: phase)!)
        bytes[6] = (bytes[6] & 0x0F) | 0x80 // version 8: custom
        // The version nibble overwrote 4 bits of the timestamp; keep them in a free byte.
        bytes[10] = UInt8(truncatingIfNeeded: millis >> 8) & 0xF0
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

/// A gating bypass ("open for N min") taken during focus.
public struct Bypass: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var at: Date
    public var minutes: Double
    public var deviceID: String

    public init(id: UUID = UUID(), at: Date, minutes: Double, deviceID: String) {
        self.id = id
        self.at = at
        self.minutes = minutes
        self.deviceID = deviceID
    }
}
