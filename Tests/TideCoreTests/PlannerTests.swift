import Foundation
import Testing
import TideCore

struct PlannerTests {
    typealias Fixture = ExecutionSamples
    private let now = Date(timeIntervalSince1970: 1_704_067_200)
    private let suffix = "/target/debug/incremental"

    @Test func sampleRecomputesAfterAChangeOrMove() {
        let archive = "Archive/Orbit" + suffix
        let active = "Work/Orbit" + suffix
        let harbor = "Harbor" + suffix
        let initial = Planner(report: Sample.report(now: now), protectedPaths: [active], now: now)
        #expect(initial.protectedCount == 1)
        #expect(initial.excludedCount == 3)
        #expect(initial.eligibleBytes == 8_600_000_000)
        #expect(initial.plan(goalBytes: 2_000_000_000).suggestions.map(\.path) == [archive])
        #expect(initial.plan(goalBytes: 8_600_000_000).meetsGoal)
        #expect(initial.selected.isEmpty)

        let changed = Planner(report: Sample.report(now: now, changed: true), selected: [archive], now: now)
        #expect(changed.hasInvalidSelection)
        #expect(changed.selectedBytes == 0)
        #expect(changed.plan(goalBytes: 8_600_000_000).shortfallBytes == 2_400_000_000)

        let after = Planner(report: Sample.report(now: now, removed: [harbor]), selected: [harbor], now: now)
        #expect(after.hasInvalidSelection)
        #expect(after.selected.isEmpty)
        #expect(after.eligibleBytes == 2_400_000_000)
    }

    @Test func realScannerProducesAReviewableEstimateOnlyForAnIdleFixture() async throws {
        let manager = FileManager.default
        let root = Fixture.temporaryDirectory.appending(path: UUID().uuidString)
        let project = root.appending(path: "Generated")
        let cache = project.appending(path: "target/debug/incremental")
        let crate = cache.appending(path: "fixture-0000000000000")
        let session = crate.appending(path: "s-0000000000-0000000-0000000000000000000000000")
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: session, withIntermediateDirectories: true)
        for (path, value) in [
            ("Cargo.toml", "[package]\nname = \"fixture\"\nversion = \"0.0.1\""),
            ("target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55"),
            ("target/.rustc_info.json", "{\"rustc_fingerprint\":1}"),
        ] {
            try Data(value.utf8).write(to: project.appending(path: path))
        }
        let old = Date(timeIntervalSinceNow: -21 * 86_400)
        for file in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
            let url = session.appending(path: file)
            try Data(repeating: 1, count: 8101).write(to: url)
            try manager.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        for directory in [session, crate, cache] {
            try manager.setAttributes([.modificationDate: old], ofItemAtPath: directory.path)
        }

        let scan = try await Scanner.scan(root)
        let item = try #require(scan.candidates.first { $0.path == "Generated" + suffix })
        let estimate = Planner(report: scan).plan(goalBytes: 1)
        #expect(estimate.suggestions == [item])
        #expect(estimate.suggestedBytes == item.bytes)
        #expect(Planner(report: scan, protectedPaths: [item.path]).eligibleBytes == 0)
        let review = try CleanupPlan(root: root, report: scan, selected: [item], revision: 1)
        #expect(review.selected == estimate.suggestions)

        try manager.setAttributes([.modificationDate: Date()], ofItemAtPath: session.path)
        let refreshed = Planner(report: try await Scanner.scan(root), selected: [item.path])
        #expect(refreshed.hasInvalidSelection)
        #expect(refreshed.plan(goalBytes: item.bytes).shortfallBytes == item.bytes)
    }

    @Test func countsAllocatedBytesOnceAndPreservesExistingSelection() {
        let first = Fixture.cargo(bytes: 50)
        let other = Fixture.cargo("B" + suffix, inode: 8, bytes: 40)
        let planner = Planner(report: Fixture.report([other, first]), selected: [first.path], now: now)
        #expect(first.logical != first.bytes)
        #expect(!planner.hasInvalidSelection)
        #expect(planner.available == [other])
        #expect(planner.eligibleBytes == 90)
        for goal: UInt64 in [0, 25, 50] {
            let plan = planner.plan(goalBytes: goal)
            #expect(plan.meetsGoal)
            #expect(plan.totalBytes == 50)
            #expect(plan.shortfallBytes == 0)
            #expect(plan.suggestions.isEmpty)
        }
        let over = planner.plan(goalBytes: 91)
        #expect(!over.meetsGoal)
        #expect(over.suggestions == [other])
        #expect(over.selectedBytes == 50)
        #expect(over.suggestedBytes == 40)
        #expect(over.totalBytes == 90)
        #expect(over.shortfallBytes == 1)
        #expect(planner.selected == [first])
    }

    @Test func neverSuggestsCachesWhenReviewIsUnavailable() {
        let item = Fixture.cargo()
        for planner in [
            Planner(report: Fixture.report([item], complete: false), now: now),
            Planner(report: Fixture.report([item]), canReview: false, now: now),
            Planner(report: Fixture.report([]), now: now),
        ] {
            #expect(planner.available.isEmpty)
            #expect(planner.plan(goalBytes: .max).shortfallBytes == UInt64.max)
        }
    }

    @Test func protectionRespectsComponentsEvenForPreviouslySelectedPaths() {
        let item = Fixture.cargo()
        let sibling = Fixture.cargo("Orbit-Old" + suffix, inode: 8)
        let report = Fixture.report([item, sibling])
        for pin in [item.path, "ORBIT", item.path + "/session"] {
            let planner = Planner(report: report, selected: [item.path], protectedPaths: [pin], now: now)
            #expect(planner.selected.isEmpty)
            #expect(planner.hasInvalidSelection)
            #expect(planner.protectedCount == 1)
            #expect(planner.eligibleBytes == sibling.bytes)
            #expect(planner.plan(goalBytes: .max).suggestions == [sibling])
        }
    }

    @Test func suggestionsRemainCompatibleWithReviewWhenExplicitlyAdded() throws {
        let empty = Fixture.cargo(bytes: 0)
        let next = Fixture.cargo("Next" + suffix, inode: 8)
        let pinned = Fixture.cargo("Pinned" + suffix, inode: 9)
        let report = Fixture.report([empty, next, pinned])
        let pins: Set<String> = [pinned.path]
        let planner = Planner(report: report, selected: [empty.path], protectedPaths: pins, now: now)
        let plan = planner.plan(goalBytes: next.bytes)
        #expect(planner.selected == [empty])
        #expect(plan.suggestions == [next])
        let review = try CleanupPlan(
            root: Fixture.root, report: report, selected: planner.selected + plan.suggestions,
            revision: 1, protectedPaths: pins
        )
        #expect(review.selected == [empty, next])
    }

    @Test func onlySupportedQuietCachesCanContribute() {
        let cutoff = Int64(now.timeIntervalSince1970) - 14 * 86_400
        let boundary = Fixture.cargo(modified: cutoff)
        let planner = Planner(report: Fixture.report([boundary]), now: now)
        #expect(planner.available == [boundary])

        for item in [
            Fixture.cargo(modified: cutoff + 1), Fixture.cargo(modified: 0),
            Fixture.cargo(kind: "node"), Fixture.cargo(eligible: false),
            Fixture.cargo(fingerprint: ""), Fixture.cargo("Other/target"),
            Fixture.cargo(inode: 0), Fixture.cargo(inode: 2),
            Fixture.cargo(device: 24), Fixture.cargo("../Outside" + suffix),
        ] {
            let report = Fixture.report([item])
            #expect(Planner(report: report, now: now).available.isEmpty)
            #expect(Planner(report: report, selected: [item.path], now: now).selected.isEmpty)
        }
        let empty = Planner(report: Fixture.report([Fixture.cargo(bytes: 0)]), now: now)
        #expect(empty.plan(goalBytes: 1).suggestions.isEmpty)
    }

    @Test func ambiguousPathsAndAliasesCannotInflateTheEstimate() {
        let item = Fixture.cargo()
        for conflict in [
            item, Fixture.cargo(inode: 8), Fixture.cargo("Elsewhere" + suffix),
            Fixture.cargo(item.path.lowercased(), inode: 8),
            Fixture.cargo(item.path + "/Nested" + suffix, inode: 8),
        ] {
            let planner = Planner(report: Fixture.report([item, conflict]), now: now)
            #expect(planner.eligibleBytes == 0)
            #expect(planner.plan(goalBytes: 1).suggestions.isEmpty)
        }
    }

    @Test func unicodeAliasesCannotInheritASelectionOrBypassAPin() {
        let observed = Fixture.cargo("Café" + suffix)
        let other = "Cafe\u{301}" + suffix
        #expect(other == observed.path)
        #expect(!other.utf8.elementsEqual(observed.path.utf8))
        let report = Fixture.report([observed])
        let stale = Planner(report: report, selected: [other], now: now)
        #expect(stale.hasInvalidSelection)
        #expect(stale.selected.isEmpty)
        #expect(stale.eligibleBytes == 0)
        #expect(stale.plan(goalBytes: 1).suggestions.isEmpty)
        let pinned = Planner(report: report, protectedPaths: [other], now: now)
        #expect(pinned.protectedCount == 1)
        #expect(pinned.eligible.isEmpty)
    }

    @Test func exactMaximumIsRepresentableButOverflowDisablesSuggestions() {
        let big = Fixture.cargo(bytes: .max - 1)
        let small = Fixture.cargo("Small" + suffix, inode: 8, bytes: 1)
        let report = Fixture.report([big, small])
        let planner = Planner(report: report, selected: [big.path], now: now)
        #expect(!planner.overflowed)
        #expect(planner.eligibleBytes == UInt64.max)
        let plan = planner.plan(goalBytes: .max)
        #expect(plan.meetsGoal)
        #expect(plan.suggestions == [small])
        #expect(plan.totalBytes == UInt64.max)

        let extra = Fixture.cargo("Extra" + suffix, inode: 9, bytes: 1)
        let invalid = Planner(report: Fixture.report([big, small, extra]), selected: [big.path], now: now)
        #expect(invalid.overflowed)
        #expect(invalid.selected.isEmpty)
        #expect(invalid.available.isEmpty)
        #expect(!invalid.plan(goalBytes: 1).meetsGoal)
    }

    @Test func takesTheSmallestSufficientLastCacheAndBreaksTiesStably() {
        let big = Fixture.cargo(bytes: 100)
        let medium = Fixture.cargo("M" + suffix, inode: 8, bytes: 70)
        let newest = Fixture.cargo("A" + suffix, inode: 9, bytes: 50, modified: 1_600_000_000)
        let oldest = Fixture.cargo("B" + suffix, inode: 10, bytes: 50)
        let tied = Fixture.cargo("C" + suffix, inode: 11, bytes: 50)
        let rows = [tied, newest, big, medium, oldest]
        for order in [rows, Array(rows.reversed())] {
            let planner = Planner(report: Fixture.report(order), now: now)
            #expect(planner.plan(goalBytes: 50).suggestions == [oldest])
            #expect(planner.plan(goalBytes: 51).suggestions == [medium])
            #expect(planner.plan(goalBytes: 150).suggestions == [big, oldest])
            #expect(planner.plan(goalBytes: 151).suggestions == [big, medium])
        }
    }

    @Test func minimumAdditionalCountMatchesExhaustiveSearch() {
        let sizes: [UInt64] = [3, 6, 6, 10]
        let rows = sizes.enumerated().map { index, bytes in
            Fixture.cargo("Cache\(index)" + suffix, inode: UInt64(index + 7), bytes: bytes)
        }
        let subsets = (0..<(1 << rows.count)).map { mask in
            rows.indices.filter { mask & (1 << $0) != 0 }.map { rows[$0] }
        }
        let report = Fixture.report(rows)
        for existing in subsets {
            let selected = Set(existing.map(\.path))
            let planner = Planner(report: report, selected: selected, now: now)
            #expect(planner.eligible == [rows[3], rows[1], rows[2], rows[0]])
            let options = subsets.filter { selected.isDisjoint(with: $0.map(\.path)) }
            for goal in UInt64(0)...26 {
                let plan = planner.plan(goalBytes: goal)
                let minimum = options.filter { extra in
                    (existing + extra).reduce(UInt64(0)) { $0 + $1.bytes } >= goal
                }.map(\.count).min()
                #expect(plan.meetsGoal == (minimum != nil))
                #expect(plan.suggestions.count == (minimum ?? rows.count - existing.count))
                #expect(selected.isDisjoint(with: plan.suggestions.map(\.path)))
                let total = (existing + plan.suggestions).reduce(UInt64(0)) { $0 + $1.bytes }
                #expect(plan.totalBytes == total)
                #expect(plan.shortfallBytes == (goal > plan.totalBytes ? goal - plan.totalBytes : 0))
            }
        }
    }

    @Test func customTargetsRoundTripExactlyInEveryUnit() {
        #expect(Planner.Unit.suggested(for: 999).rawValue == "B")
        #expect(Planner.Unit.suggested(for: 1_000).rawValue == "KB")
        #expect(Planner.Unit.suggested(for: .max).rawValue == "EB")
        let sizes: [UInt64] = [1, 999, 1_250_000_001, (1 << 53) + 1, .max]
        for locale in [Locale(identifier: "en_US"), Locale(identifier: "de_DE")] {
            for unit in Planner.Unit.allCases {
                for bytes in sizes {
                    let text = unit.text(for: bytes, locale: locale)
                    #expect(unit.bytes(from: text, locale: locale) == bytes)
                }
            }
        }
    }

    @Test func customTargetsRequireWholeBytesAndCompleteLocalizedInput() {
        let gb = Planner.Unit.suggested(for: 1_000_000_000)
        let english = Locale(identifier: "en_US")
        let german = Locale(identifier: "de_DE")
        #expect(gb.rawValue == "GB")
        #expect(gb.bytes(from: "1,25", locale: german) == 1_250_000_000)
        #expect(gb.bytes(from: "18446744073.709551615", locale: english) == UInt64.max)
        for invalid in [
            "", "0", "-1", "1.2 GB", "1e3", "1,000", "1..5", "0.0000000001",
            "18446744073.709551616", "18446744073709551616",
        ] {
            #expect(gb.bytes(from: invalid, locale: english) == nil)
        }
    }

    @Test func sampleScaleOffersBothReachableAndUnreachableGoals() {
        let scale = Planner.Scale(eligibleBytes: 8_600_000_000)
        #expect(scale.stepBytes == 100_000_000)
        #expect(scale.count == 100)
        #expect(scale.defaultBytes == 5_000_000_000)
        #expect(scale.presets == [2_000_000_000, 5_000_000_000, 8_000_000_000, 10_000_000_000])
        #expect(scale.index(for: 1_049_999_999) == 10)
        #expect(scale.index(for: 1_050_000_001) == 11)
    }

    @Test func sliderStopsRemainDistinctAndRoundTripAtTheLimits() {
        let totals: [UInt64] =
            Array(UInt64(0)...110) + [
                1_025, 999_999, 10_000_000_000, 1 << 53, UInt64(Int64.max), .max - 1, .max,
            ]
        for total in totals {
            let scale = Planner.Scale(eligibleBytes: total)
            #expect((4...110).contains(scale.count))
            #expect(scale.presets.contains(scale.defaultBytes))
            #expect(total == 0 || scale.defaultBytes <= total)
            #expect(scale.index(for: 0) == 1)
            #expect(scale.index(for: .max) == scale.count)
            #expect(scale.bytes(at: .min) == scale.bytes(at: 1))
            #expect(scale.bytes(at: .max) == scale.bytes(at: scale.count))
            var previous: UInt64 = 0
            for index in 1...scale.count {
                let stop = scale.bytes(at: index)
                #expect(stop > previous)
                #expect(scale.index(for: stop) == index)
                previous = stop
            }
            #expect(previous > total || previous == UInt64.max)
        }
    }
}

extension PlannerTests {
    @Test func batchBudgetAndAgeNeverExpandConsent() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let report = Sample.report(now: now)
        let planner = Planner(report: report, now: now)
        let capped = planner.plan(goalBytes: .max, maximumCount: 1)
        #expect(capped.suggestions.count == 1)
        #expect(capped.hitBatchLimit)
        #expect(capped.suggestions.first?.project == "Harbor")
        let small = planner.plan(goalBytes: 100, order: .smallest)
        #expect(small.suggestions.first?.project == "Orbit")
        #expect(planner.plan(goalBytes: 100, order: .oldest).suggestions.first?.project == "Harbor")
        #expect(planner.plan(goalBytes: 100, maximumCount: 0).suggestions.isEmpty)
        let existing = try #require(small.suggestions.first)
        let revised = Planner(report: report, selected: [existing.path], now: now)
        let strict = revised.plan(goalBytes: 9_000_000_000, maximumCount: 2, minimumDays: 180)
        #expect(strict.ageExcludedCount == 1)
        #expect(strict.suggestions.isEmpty)
        #expect(strict.selectedBytes == existing.bytes)
        #expect(strict.shortfallBytes == 9_000_000_000 - existing.bytes)
        #expect(!strict.hitBatchLimit)
    }
}
