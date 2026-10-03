import Foundation
@testable import UpomoCore

/// A fixed reference instant: 2026-01-05 09:00 UTC (a Monday).
let t0 = Date(timeIntervalSince1970: 1_767_603_600)

func minutes(_ m: Double) -> TimeInterval { m * 60 }

extension Date {
    func plus(minutes m: Double) -> Date { self + m * 60 }
}

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2 // Monday
    return calendar
}()

func makeEngine(_ settings: Settings = .default, device: String = "mac") -> TimerEngine {
    TimerEngine(settings: settings, deviceID: device)
}

func freshState(_ settings: Settings = .default, at date: Date = t0, device: String = "mac") -> TimerState {
    TimerState.initial(settings: settings, now: date, deviceID: device)
}
