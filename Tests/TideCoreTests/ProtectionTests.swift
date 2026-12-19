import Foundation
import Testing

@testable import TideCore

/// Disposable projects only. Never invoke the system Trash API.
struct ProtectionTests {
    private let base = ExecutionSamples.temporaryDirectory.appending(path: UUID().uuidString)
    private var workspace: URL { base.appending(path: "Workspace") }
    private var storage: URL { base.appending(path: "Pins") }
    private let manager = FileManager.default

    private func project(at url: URL) throws {
        let cache = url.appending(path: "target/debug/incremental")
        let crate = cache.appending(path: "fixture-0000000000000")
        let session = crate.appending(path: "s-0000000000-0000000-0000000000000000000000000")
        try manager.createDirectory(at: session, withIntermediateDirectories: true)
        for file in ["Cargo.toml", "target/CACHEDIR.TAG", "target/.rustc_info.json"] {
            try Data("fixture".utf8).write(to: url.appending(path: file))
        }
        let old: [FileAttributeKey: Any] = [.modificationDate: Date(timeIntervalSinceNow: -21 * 86_400)]
        for name in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
            let file = session.appending(path: name)
            try Data(repeating: 1, count: 8192).write(to: file)
            try manager.setAttributes(old, ofItemAtPath: file.path)
        }
        for folder in [session, crate, cache] { try manager.setAttributes(old, ofItemAtPath: folder.path) }
    }

    @Test func parentPinFollowsNarrowerGrantsAndInScopeRenames() async throws {
        defer { try? manager.removeItem(at: base) }
        let parent = workspace.appending(path: "node_modules")
        let renamed = workspace.appending(path: "Renamed")
        let sibling = workspace.appending(path: "node_modules-backup")
        try project(at: parent.appending(path: "Addon"))
        try project(at: sibling.appending(path: "Addon"))
        let report = try await Scanner.scan(workspace)
        let node = try #require(report.candidates.first { $0.path == "node_modules" })
        let store = try ProtectionStore(directory: storage)
        let pins = try store.setProtected(true, root: report.root, candidate: node, expected: store.load())
        var index = ProtectionIndex()

        func checkInherited(_ root: URL) async throws {
            let next = try await Scanner.scan(root)
            let item = try #require(
                next.candidates.first { $0.eligible && !$0.path.hasPrefix("node_modules-backup/") })
            let coverage = try index.coverage(in: next, pins: pins)
            #expect(coverage.directPaths.isEmpty)
            #expect(coverage.inheritedPaths == [item.path])
            #expect(coverage.protectedPaths == [item.path])
            #expect(throws: CleanupError.protected) {
                try CleanupPlan(
                    root: root, report: next, selected: [item], revision: 1,
                    protectedPaths: coverage.protectedPaths)
            }
            // A mistaken direct unpin of an inherited row cannot drop the parent pin.
            #expect(try store.setProtected(false, root: next.root, candidate: item, expected: pins) == pins)
        }

        try await checkInherited(parent)
        try await checkInherited(parent.appending(path: "Addon"))
        try manager.moveItem(at: parent, to: renamed)
        try await checkInherited(renamed)
        try await checkInherited(workspace)

        let adjacent = try await Scanner.scan(sibling)
        let item = try #require(adjacent.candidates.first { $0.eligible })
        let coverage = try index.coverage(in: adjacent, pins: pins)
        #expect(coverage.protectedPaths.isEmpty)
        _ = try CleanupPlan(
            root: sibling, report: adjacent, selected: [item], revision: 1,
            protectedPaths: coverage.protectedPaths)
    }

    @Test(arguments: [false, true])
    func unpinPreservesTheOtherSideAcrossRelaunch(removeFromNarrowScan: Bool) async throws {
        defer { try? manager.removeItem(at: base) }
        let original = workspace.appending(path: "Archive")
        let moved = workspace.appending(path: "Moved")
        try project(at: original)
        let before = try await Scanner.scan(workspace)
        let item = try #require(before.candidates.first { $0.eligible })
        let store = try ProtectionStore(directory: storage)
        let saved = try store.setProtected(true, root: before.root, candidate: item, expected: store.load())
        try manager.moveItem(at: original, to: moved)
        try project(at: original)
        let both = try await Scanner.scan(workspace)
        let replacement = try #require(both.candidates.first { $0.path == item.path })
        let relocated = try #require(both.candidates.first { $0.inode == item.inode })
        #expect(replacement.inode != relocated.inode)
        let coverage = try saved.coverage(in: both)
        #expect(coverage.directPaths == [replacement.path, relocated.path])
        #expect(coverage.partialPaths == coverage.directPaths)

        let removing: ScanReport
        if removeFromNarrowScan { removing = try await Scanner.scan(moved) } else { removing = both }
        let target = try #require(
            removing.candidates.first {
                $0.inode == (removeFromNarrowScan ? relocated.inode : replacement.inode)
            })
        let updated = try store.setProtected(false, root: removing.root, candidate: target, expected: saved)
        #expect(updated.count == 1)
        let relaunched = try ProtectionStore(directory: storage)
        let loaded = try relaunched.load()
        #expect(loaded == updated)
        let remaining = removeFromNarrowScan ? replacement : relocated
        #expect(try loaded.coverage(in: both).protectedPaths == [remaining.path])
        let cleared = try relaunched.setProtected(
            false, root: both.root, candidate: remaining, expected: loaded)
        #expect(cleared.count == 0)
        #expect(try store.load() == cleared)
    }

    @Test func lostPinStateDuringPreflightStopsBeforeTheMover() async throws {
        defer { try? manager.removeItem(at: base) }
        let root = workspace
        let storeURL = storage
        let state = storage.appending(path: "pins.json")
        try project(at: root)
        let report = try await Scanner.scan(root)
        let item = try #require(report.candidates.first { $0.eligible })
        let store = try ProtectionStore(directory: storage)
        let expected = try store.load()
        let plan = try CleanupPlan(
            root: root, report: report, selected: [item], revision: 1,
            protectedPaths: expected.coverage(in: report).protectedPaths)
        let journal = try ExecutionJournal(directory: base.appending(path: "Receipts"))
        let executor = CleanupExecutor(journal: journal) { _, _ in
            Issue.record("Cleanup proceeded without verified pins")
            return .failed
        }
        let lease = try store.acquireReview(expected: expected)
        let receipt = try await executor.execute(plan) {
            // A second app cannot edit pins during an active review.
            let other = try ProtectionStore(directory: storeURL)
            #expect(throws: ProtectionError.busy) {
                try other.setProtected(true, root: report.root, candidate: item, expected: expected)
            }
            let live = try await Scanner.scan(root)
            // An external loss of the store still has to invalidate approval.
            try FileManager.default.removeItem(at: state)
            return live
        } currentRevision: {
            do { try lease.check() } catch { return .max }
            return 1
        }
        #expect(receipt.items.map(\.state) == [.skipped])
        #expect(receipt.items.first?.detail == CleanupError.changed.localizedDescription)
    }

    @Test func normalizedAncestorPrefixesHaveComponentBoundaries() throws {
        let pin = Protection(path: "/Synthetic/WÖRK/Café/node_modules", device: 42, inode: 124)
        let pins = ProtectionSnapshot(pairs: [pin])
        let item = ExecutionSamples.cargo("cache")
        var index = ProtectionIndex()
        for (name, expected) in [("NODE_MODULES", true), ("NODE_MODULES-old", false)] {
            let root = URL(filePath: "/synthetic/wo\u{308}rk/cafe\u{301}/" + name + "/Addon")
            let report = ExecutionSamples.report([item], root: root)
            let result = try index.coverage(in: report, pins: pins)
            #expect(result.inheritedPaths.contains(item.path) == expected)
        }
    }

    @Test func cachedIndexHandlesTheScannerLimitAndPinChanges() throws {
        let items = (0..<4096).map { n in
            let id = UInt64(4 * n + 100)
            return Candidate(
                path: "Checkout-\(n)/target/debug/incremental", project: "Example", kind: "cargo",
                bytes: 100, logical: 100, files: 1, modified: 1, eligible: true,
                reason: "Fixture", fingerprint: "Fixture", device: 42, inode: id + 3,
                ancestorInodes: [id, id + 1, id + 2]
            )
        }
        let report = ExecutionSamples.report(items)
        let elsewhere = ProtectionSnapshot(
            pairs: Set(
                items.map {
                    Protection(path: "/Other/" + $0.path, device: 43, inode: $0.inode)
                }))
        let here = ProtectionSnapshot(pairs: Set(items.map { Protection(root: report.root, candidate: $0) }))
        var index = ProtectionIndex()
        #expect(try index.coverage(in: report, pins: elsewhere).protectedPaths.isEmpty)
        let result = try index.coverage(in: report, pins: here)
        #expect(result.directPaths.count == items.count)
        #expect(result.partialPaths.isEmpty)
        #expect(result.inheritedPaths.isEmpty)
    }

    @Test func cacheInvalidatesWhenOnlyTheAncestorIdentityChanges() throws {
        var index = ProtectionIndex()
        let pins = ProtectionSnapshot(pairs: [Protection(path: "/Previous", device: 42, inode: 100)])
        func report(_ ids: [UInt64]) -> ScanReport {
            ExecutionSamples.report([
                Candidate(
                    path: "Parent/Cache", project: "Example", kind: "node", bytes: 1, logical: 1,
                    files: 1, modified: 1, eligible: false, reason: "", fingerprint: "",
                    device: 42, inode: 200, ancestorInodes: ids
                )
            ])
        }
        #expect(try index.coverage(in: report([100]), pins: pins).inheritedPaths == ["Parent/Cache"])
        #expect(try index.coverage(in: report([101]), pins: pins).inheritedPaths.isEmpty)
        for ids: [UInt64] in [[], [0], [2], [200], [101, 102]] {
            #expect(throws: ProtectionError.incomplete) { try index.coverage(in: report(ids), pins: pins) }
        }
    }

    @Test func missingAncestryFailsClosedUnlessThereAreNoPins() throws {
        let item = ExecutionSamples.cargo()
        let report = ExecutionSamples.report([item])
        let pins = ProtectionSnapshot(pairs: [Protection(path: "/Synthetic/Elsewhere", device: 42, inode: 100)])
        #expect(throws: ProtectionError.incomplete) { try pins.coverage(in: report) }
        #expect(try ProtectionSnapshot(pairs: []).coverage(in: report).protectedPaths.isEmpty)
    }
}
