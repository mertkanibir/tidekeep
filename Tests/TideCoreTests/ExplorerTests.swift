import Foundation
import Testing

@testable import TideCore

struct ExplorerTests {
    private func file(
        _ path: String, inode: UInt64, allocated: UInt64 = 100, logical: UInt64 = 100,
        modified: Int64? = 10, nanos: Int64? = 0
    ) -> Item {
        Item(
            path: path, bytes: allocated, logical: logical, files: 1, directory: false,
            device: 47, inode: inode, modified: modified, modifiedNs: nanos,
            changed: 21, changedNs: 123
        )
    }

    @Test func classifiesOnlyTheLeafExtension() {
        let examples: [(String, ExplorerKind)] = [
            ("Edits/final.MOV", .video), ("Light.exr", .image), ("Mix.AIFF", .audio),
            ("Exports/project.tar.gz", .archive), ("Book.Pdf", .document),
            ("Installer.dmg", .diskImage), ("Sources/Tool.swift", .developer),
            ("Images.png/README", .other), ("draft.mov.unknown", .other), (".mov", .other),
        ]
        for (path, kind) in examples {
            #expect(ExplorerKind.classify(path) == kind, "Unexpected category for \(path)")
        }
    }

    @Test func displayPathsKeepLiteralNamesAndUseOneSeparator() {
        let path = "Export #2/海/Cafe\u{301} %2F.mov"
        #expect(ExplorerPath.name(path) == "Cafe\u{301} %2F.mov")
        #expect(ExplorerPath.parent(path) == "Export #2/海")
        #expect(ExplorerPath.parent("Take.mov").isEmpty)
        #expect(ExplorerPath.full(root: "", path: path) == path)
        for root in ["/", "/Fixture/", "/Fixture", "Sample Projects"] {
            let expected = (root.hasSuffix("/") ? root : root + "/") + path
            let full = ExplorerPath.full(root: root, path: path)
            #expect(full.utf8.elementsEqual(expected.utf8))
        }
    }

    @Test func pastedFullPathFindsOnlyTheCorrespondingScanRecord() {
        let fileA = file("Archive/Fog.mov", inode: 1)
        let fileB = file("Edit/Fog.mov", inode: 2)
        let root = "/Synthetic Projects/Harbor"
        let text = ExplorerPath.full(root: root, path: fileB.path)
        let result = ExplorerProjection([fileA, fileB], query: .init(text: text), root: root)
        #expect(result.items == [fileB])
        #expect(result.totals.count == 2)
        #expect(result.visible.count == 1)
    }

    @Test func chartKeepsWholeListTotalsAndRowsKeepScanIdentity() {
        let first = file("Work/Take.mov", inode: 1, allocated: 40, logical: 5)
        let second = file("Cut/Take.mov", inode: 2, allocated: 20, logical: 5)
        let image = file("Cut/Still.png", inode: 3, allocated: 10, logical: 95)
        let files = [first, second, image]
        let all = ExplorerProjection(files)
        #expect(all.items == files)
        #expect(all.slices.map(\.kind) == [.video, .image])
        #expect(all.slices.map { $0.totals.count } == [2, 1])
        #expect(all.slices.map { $0.totals[.allocated] } == [60, 10])
        #expect(all.slices.map { $0.totals[.logical] } == [10, 95])

        let filtered = ExplorerProjection(files, query: .init(kind: .video, metric: .logical, folder: "Cut"))
        #expect(filtered.items == [second])
        #expect(filtered.slices.map(\.kind) == [.image, .video])
        #expect(filtered.slices.map { $0.totals.count } == [1, 2])
        #expect(filtered.totals.count == 3)
        #expect(filtered.totals.allocated == 70)
        #expect(filtered.totals.logical == 105)
        #expect(filtered.visible.count == 1)
        #expect(filtered.visible.allocated == 20)
        #expect(filtered.visible.logical == 5)
    }

    @Test func searchTypeFolderAndInclusiveMinimumIntersect() {
        let hit = file("Mix/Café/Rough/Take.mov", inode: 1, allocated: 60, logical: 100)
        let below = file("Mix/Café/Final.mov", inode: 2, allocated: 100, logical: 99)
        let files = [
            hit, below, file("Mix/Café/Still.png", inode: 3),
            file("Mix/Sea.mov", inode: 4), file("Mixer/Café/Take.mov", inode: 5),
            file("mix/Café/Take.mov", inode: 6),
        ]
        let logical = ExplorerQuery(
            text: "  CAFE\n", kind: .video, metric: .logical, minimum: 100, folder: "Mix")
        let allocated = ExplorerQuery(text: "cafe", kind: .video, minimum: 100, folder: "Mix")
        #expect(ExplorerProjection(files, query: logical).items == [hit])
        #expect(ExplorerProjection(files, query: allocated).items == [below])
    }

    @Test func folderSelectionAndTieBreaksRespectExactUTF8() {
        let nfc = file("Caf\u{e9}/Clip.mov", inode: 1)
        let nfd = file("Cafe\u{301}/Clip.mov", inode: 2)
        let files = [nfc, nfd]
        #expect(ExplorerProjection(files).items == [nfd, nfc])
        #expect(ExplorerProjection(files, query: .init(folder: "Caf\u{e9}")).items == [nfc])
        #expect(ExplorerProjection(files, query: .init(folder: "Cafe\u{301}")).items == [nfd])
    }

    @Test func ordersBySelectedMetricLeafNameAndPreciseModificationTime() {
        let earlier = file("A/Take 10.mov", inode: 1, allocated: 1, logical: 90, nanos: 1)
        let later = file("B/Take 2.mov", inode: 2, allocated: 2, logical: 90, nanos: 2)
        let newest = file("C/Take 1.mov", inode: 3, allocated: 2, logical: 45, modified: 11)
        let unknown = file("D/Take 1.mov", inode: 4, allocated: 3, logical: 1, modified: nil, nanos: nil)
        let files = [unknown, newest, later, earlier]
        func ordered(_ order: ExplorerOrder, _ metric: ExplorerMetric = .allocated) -> [Item] {
            ExplorerProjection(files, query: .init(metric: metric, order: order)).items
        }
        #expect(ordered(.largest) == [unknown, later, newest, earlier])
        #expect(ordered(.smallest) == [earlier, later, newest, unknown])
        #expect(ordered(.largest, .logical) == [earlier, later, newest, unknown])
        #expect(ordered(.smallest, .logical) == [unknown, newest, earlier, later])
        #expect(ordered(.name) == [newest, unknown, later, earlier])
        #expect(ordered(.newest) == [newest, later, earlier, unknown])
    }

    @Test func scanLimitAppliesBeforeFilteringAndSorting() {
        let files =
            (1...100).map { file("Clip-\($0).mov", inode: UInt64($0)) }
            + [file("Extra.zip", inode: 101, allocated: 999)]
        let all = ExplorerProjection(files)
        #expect(all.items.count == 100)
        #expect(all.slices.map(\.kind) == [.video])
        let filtered = ExplorerProjection(files, query: .init(text: "Extra"))
        #expect(filtered.totals.count == 100)
        #expect(filtered.items.isEmpty)
        #expect(filtered.visible.count == 0)
        #expect(filtered.visible.allocated == 0)
        #expect(filtered.visible.logical == 0)
    }

    @Test func emptyInputAndOverflowHaveDefinedTotals() {
        let empty = ExplorerProjection([])
        #expect(empty.slices.isEmpty)
        #expect(empty.items.isEmpty)
        #expect(empty.totals.allocated == 0)
        #expect(empty.totals.logical == 0)

        let files = [
            file("Max.mov", inode: 1, allocated: .max, logical: .max),
            file("One.mov", inode: 2, allocated: 1, logical: 1),
            file("Max.jpg", inode: 3, allocated: .max, logical: .max),
        ]
        let result = ExplorerProjection(files)
        #expect(result.totals.allocated == UInt64.max)
        #expect(result.visible.logical == UInt64.max)
        #expect(result.slices.map { $0.totals.allocated } == [UInt64.max, UInt64.max])
        #expect(result.slices.map { $0.totals.logical } == [UInt64.max, UInt64.max])
        #expect(result.slices.map(\.kind) == [.image, .video])
    }

    @Test func matchFilterUsesOnlyConfirmedRowsAndPreservesTheWholeChart() {
        let hit = file("Cut/Take.mov", inode: 1, allocated: 80)
        let peer = file("Backup/Take.mov", inode: 2, allocated: 95)
        let sameLength = file("Cut/Take 2.mov", inode: 3, allocated: 80)
        let poster = file("Cut/Take.png", inode: 4, allocated: 90, logical: 60)
        let still = file("Art/Still.png", inode: 5, allocated: 85, logical: 60)
        let files = [hit, peer, sameLength, poster, still]
        let film = ContentGroup(items: [peer, hit])
        let art = ContentGroup(items: [still, poster])
        let comparison = ComparisonReport(groups: [film, art], considered: 5, compared: 5, skipped: 0)
        #expect(comparison.group(containing: hit) == film)
        #expect(comparison.group(containing: poster) == art)
        #expect(comparison.group(containing: sameLength) == nil)

        let all = ExplorerProjection(files, comparison: comparison)
        #expect(all.items == ExplorerProjection(files).items)
        let matches = ExplorerQuery(matchesOnly: true)
        #expect(ExplorerProjection(files, query: matches).items.isEmpty)
        let confirmed = ExplorerProjection(files, query: matches, comparison: comparison)
        #expect(confirmed.items == [peer, poster, still, hit])
        let query = ExplorerQuery(text: "take", kind: .video, minimum: 80, folder: "Cut", matchesOnly: true)
        let filtered = ExplorerProjection(files, query: query, comparison: comparison)
        #expect(filtered.items == [hit])
        #expect(filtered.visible.count == 1)
        #expect(filtered.visible.allocated == 80)
        #expect(filtered.visible.logical == 100)
        #expect(filtered.totals == all.totals)
        #expect(filtered.slices == all.slices)
    }

    @Test func confirmedRowsRequireAnUnchangedStampAndByteExactPath() {
        let original = file("Caf\u{e9}/Clip.mov", inode: 1)
        let peer = file("Copy.mov", inode: 2)
        let group = ContentGroup(items: [original, peer])
        let comparison = ComparisonReport(groups: [group], considered: 2, compared: 2, skipped: 0)
        let alternate = file("Cafe\u{301}/Clip.mov", inode: 1)
        #expect(original.path == alternate.path)
        #expect(!original.path.utf8.elementsEqual(alternate.path.utf8))
        for changed in [
            alternate, file(original.path, inode: 3), file(original.path, inode: 1, nanos: 1),
            file(original.path, inode: 1, allocated: 99), file(original.path, inode: 1, logical: 101),
        ] {
            #expect(comparison.group(containing: changed) == nil)
            let result = ExplorerProjection(
                [changed, peer], query: .init(matchesOnly: true), comparison: comparison)
            #expect(result.items == [peer])
        }
    }

    @Test func groupOrdersUseLogicalLengthPerFileMemberCountAndStableID() {
        func group(_ name: String, _ length: UInt64, _ identities: ClosedRange<UInt64>) -> ContentGroup {
            ContentGroup(items: identities.map { file("\(name)/\($0)", inode: $0, logical: length) })
        }
        let small = group("A", 40, 1...2)
        let triple = group("B", 90, 3...5)
        let first = group("C", 100, 6...7)
        let second = group("D", 100, 8...9)
        let report = ComparisonReport(
            groups: [small, second, triple, first], considered: 9, compared: 9, skipped: 0
        )
        let bySize = report.matchingGroups(query: " \n", root: "/Fixture", order: .size)
        let byMembers = report.matchingGroups(query: "", root: "/Fixture", order: .members)
        #expect(bySize == [first, second, triple, small])
        #expect(byMembers == [triple, first, second, small])
    }

    @Test func groupSearchKeepsAllPeersWhenAnyFullPathMatches() {
        let clip = ContentGroup(items: [file("Archive/One.mov", inode: 1), file("Café/Two.mov", inode: 2)])
        let other = ContentGroup(items: [file("Cut/Three.mov", inode: 3), file("Cut/Four.mov", inode: 4)])
        let report = ComparisonReport(groups: [clip, other], considered: 4, compared: 4, skipped: 0)
        let root = "/Synthetic/Exports"
        let found = report.matchingGroups(query: "  EXPORTS/cafe/TWO \n", root: root, order: .members)
        #expect(found == [clip])
        #expect(report.matchingGroups(query: "missing", root: root, order: .size).isEmpty)
    }

    @Test func lengthPeersCountPositiveLogicalSizesBeforeIdentityChecks() {
        let unstamped = Item(path: "Synthetic", bytes: 30, logical: 60, files: 1, directory: false)
        let files = [
            unstamped, file("A", inode: 1, logical: 60), file("B", inode: 2, logical: 60),
            file("C", inode: 3, logical: 70), file("D", inode: 4, logical: 70),
            file("E", inode: 5, logical: 0), file("F", inode: 6, logical: 0),
            file("G", inode: 7, logical: 80),
        ]
        #expect(ExplorerProjection.lengthPeerCount(files) == 5)
        #expect(ExplorerProjection.lengthPeerCount([]) == 0)
        let distinct = (1...100).map { file("Clip-\($0)", inode: UInt64($0), logical: UInt64($0)) }
        let extra = file("Extra", inode: 101, logical: 1)
        #expect(ExplorerProjection.lengthPeerCount(distinct) == 0)
        #expect(ExplorerProjection.lengthPeerCount(distinct + [extra]) == 0)
        #expect(ExplorerProjection.lengthPeerCount([extra] + distinct) == 2)
    }

    @Test func syntheticComparisonIsInternallyConsistentAndHasNoFileIdentities() {
        let demo = ExplorerDemo.comparison
        let files = demo.groups.flatMap(\.items)
        #expect(demo.groups.map { $0.items.count }.sorted() == [2, 3])
        #expect(demo.unpaired >= 0)
        #expect(demo.compared >= files.count)
        #expect(Set(files.map(\.path)).count == files.count)
        #expect(files.allSatisfy { $0.device == nil && $0.inode == nil })
        for group in demo.groups {
            #expect(Set(group.items.map(\.logical)).count == 1)
        }
    }
}
