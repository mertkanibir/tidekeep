/// Stable wire positions shared by the executing app, the decision simulator,
/// the Rust gate and the experimental Rattle reference model. A missing fact
/// never defaults to a positive observation.
public enum ReviewRequirement: Int, CaseIterable, Hashable, Sendable, Identifiable {
    case root = 0
    case containment = 1
    case layout = 2
    case complete = 3
    case unprotected = 4
    case quiet = 5
    case approved = 6
    case disjoint = 7
    case current = 8
    case identity = 9
    case inventory = 10
    case intent = 11

    public var id: Int { rawValue }
    public var flag: UInt16 { 1 << rawValue }

    /// Keep the wire representation explicit. Unknown high bits are rejected in Rust.
    public static func evidence(_ check: (Self) -> Bool) -> UInt16 {
        var result: UInt16 = 0
        for fact in allCases where check(fact) {
            result |= fact.flag
        }
        return result
    }
}
