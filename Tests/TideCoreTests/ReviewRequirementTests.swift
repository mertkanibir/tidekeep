import Testing
import TideCore

@Test func eachNamedFactMapsToTheRightRustDiagnostic() {
    let wireOrder: [ReviewRequirement] = [
        .root, .containment, .layout, .complete, .unprotected, .quiet, .approved, .disjoint,
        .current, .identity, .inventory, .intent,
    ]
    #expect(ReviewRequirement.allCases == wireOrder)
    #expect(ReviewRequirement.evidence { _ in true } == 0x0fff)
    for (index, missing) in wireOrder.enumerated() {
        let bits = ReviewRequirement.evidence { $0 != missing }
        #expect(bits == 0x0fff ^ (UInt16(1) << index))
        #expect(ReviewGate.firstBlocker(bits) == UInt16(index + 1))
    }
}

@Test func everyCombinationOfNamedEvidenceRoundTrips() {
    for word in UInt16(0)...0x0fff {
        let mask = ReviewRequirement.evidence { word & $0.flag != 0 }
        if word != mask {
            Issue.record("A named condition changed the approved wire format")
            return
        }
    }
    let reasons = ReviewRequirement.evidence { $0 != .identity && $0 != .unprotected }
    #expect(ReviewGate.firstBlocker(reasons) == 5)
    #expect(ReviewGate.firstBlocker(reasons | 0x1000) == 13)
}
