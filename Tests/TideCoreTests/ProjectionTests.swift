import Foundation
import Testing
import TideCore

@Test func repeatedNamesAreDifferentCheckouts() throws {
    let report = Sample.report()
    let pair = report.candidates.filter { $0.project == "Orbit" }
    #expect(pair.count == 2)
    let active = try #require(pair.first { $0.path.hasPrefix("Work/") })
    let old = try #require(pair.first { $0.path.hasPrefix("Archive/") })
    let pin = Protection(root: report.root, candidate: active)
    #expect(!pin.covers(Protection(root: report.root, candidate: old)))
    let serialized = try JSONEncoder().encode(pin)
    #expect(!String(decoding: serialized, as: UTF8.self).contains("Orbit"))
}

@Test func exampleChangesAreVisibleAndCannotBecomeRealPlans() throws {
    let now = Date()
    let first = Sample.report(now: now)
    let second = Sample.report(now: now, changed: true)
    let delta = ScanDelta(earlier: first, later: second)
    #expect(delta.changed == 1)
    #expect(delta.added == 0)
    #expect(delta.removed == 0)
    let eligible = first.candidates.filter(\.eligible)
    let last = Sample.report(now: now, removed: Set(eligible.map(\.path)))
    #expect(ScanDelta(earlier: first, later: last).netAllocation == -8_600_000_000)
    #expect(throws: CleanupError.invalidRoot) {
        _ = try CleanupPlan(root: URL(fileURLWithPath: "/sample"), report: first,
                            selected: eligible, revision: 0)
    }
}
