import CoreGraphics
import Foundation

/// When you last used the keyboard, mouse or trackpad, for pausing when you step away.
enum InputActivity {
    /// `kCGAnyInputEventType`: any kind of input. Reading the idle time needs no permission.
    private static let anyInput = CGEventType(rawValue: ~0)!

    static func lastInputAt(now: Date = Date()) -> Date {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return now.addingTimeInterval(-max(0, idle))
    }
}
