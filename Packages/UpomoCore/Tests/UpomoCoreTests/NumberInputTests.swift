import Testing
@testable import UpomoCore

@Suite struct NumberInputTests {
    @Test(arguments: [
        ("25", 25.0), (" 30 min ", 30), ("2,5", 2.5), ("2.5", 2.5), ("0.26", 0.5), ("999", 240), ("-4", 0),
    ])
    func parsesClampsAndSnaps(text: String, expected: Double) {
        #expect(NumberInput.parse(text, in: 0...240, step: 0.5) == expected)
    }

    @Test(arguments: ["", "abc", "min", ".", "-"])
    func rejectsNonNumbers(text: String) {
        #expect(NumberInput.parse(text, in: 0...240, step: 1) == nil)
    }

    @Test func wholeStepsRound() {
        #expect(NumberInput.parse("24.6", in: 1...240, step: 1) == 25)
    }

    @Test func formats() {
        #expect(NumberInput.format(25) == "25")
        #expect(NumberInput.format(0.5) == "0.5")
        #expect(NumberInput.format(2.5) == "2.5")
    }
}
