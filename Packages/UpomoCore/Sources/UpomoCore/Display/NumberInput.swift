import Foundation

/// Parsing and formatting for the typed number fields in settings.
public enum NumberInput {
    /// Reads a typed number, accepting `,` or `.` as the decimal mark and an optional unit
    /// (`"25"`, `"2,5"`, `" 30 min "`), clamps it to `range` and rounds it to multiples of `step`.
    /// Returns `nil` for anything that isn't a number, so the field can revert.
    public static func parse(_ text: String, in range: ClosedRange<Double>, step: Double) -> Double? {
        let number = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
            .prefix { $0.isNumber || $0 == "." || $0 == "-" }
        guard let value = Double(number), value.isFinite else { return nil }
        let snapped = step > 0 ? (value / step).rounded() * step : value
        return min(max(snapped, range.lowerBound), range.upperBound)
    }

    /// `25`, `2.5`, `0.5` — whole numbers without a decimal point.
    public static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
