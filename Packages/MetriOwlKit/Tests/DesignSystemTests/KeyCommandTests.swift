import Testing

@testable import DesignSystem

/// Spec mobile/app-experience, "Tastatur": next and previous entry.
struct KeyCommandTests {
    let ids = ["a", "b", "c"]

    @Test func stepsForwardAndBack() {
        #expect(EntryStepper.step(from: "a", in: ids, by: 1) == "b")
        #expect(EntryStepper.step(from: "b", in: ids, by: -1) == "a")
    }

    @Test func staysAtTheEnds() {
        #expect(EntryStepper.step(from: "c", in: ids, by: 1) == "c")
        #expect(EntryStepper.step(from: "a", in: ids, by: -1) == "a")
    }

    @Test func nothingOpenStartsAtAnEnd() {
        #expect(EntryStepper.step(from: nil, in: ids, by: 1) == "a")
        #expect(EntryStepper.step(from: nil, in: ids, by: -1) == "c")
        #expect(EntryStepper.step(from: "gone", in: ids, by: 1) == "a")
        #expect(EntryStepper.step(from: "a", in: [String](), by: 1) == nil)
    }
}
