import SwiftUI
import UpomoCore

/// A labelled number setting: a clickable field you can type into, its unit, and stepper arrows.
/// ↑/↓ in the field also step. Typed values are clamped to `range` and snapped to `step`;
/// anything that isn't a number reverts.
struct NumberStepper: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String

    @State private var text = ""
    @FocusState private var focused: Bool

    init(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 1, unit: String) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.unit = unit
    }

    /// For whole-number settings stored as `Int`.
    init(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) {
        self.init(
            title,
            value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
            range: Double(range.lowerBound)...Double(range.upperBound),
            step: 1,
            unit: unit
        )
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: $text)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .focused($focused)
                    .onSubmit(commit)
                    .onChange(of: focused) { if !focused { commit() } }
                    .onKeyPress(.upArrow) { nudge(1); return .handled }
                    .onKeyPress(.downArrow) { nudge(-1); return .handled }
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel(title)
                    .accessibilityValue("\(NumberInput.format(value)) \(unit)")
                Text(unit)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28, alignment: .leading)
                Stepper(title, value: $value, in: range, step: step)
                    .tabFocusable()
                    .labelsHidden()
            }
        }
        .onChange(of: value, initial: true) { text = NumberInput.format(value) }
    }

    private func commit() {
        if let parsed = NumberInput.parse(text, in: range, step: step), parsed != value {
            value = parsed
        }
        text = NumberInput.format(value)
    }

    private func nudge(_ direction: Double) {
        commit()
        value = min(max(value + direction * step, range.lowerBound), range.upperBound)
    }
}
