import Foundation
import Testing
import TideCore

struct FolderChangesTests {
    private func report(
        _ items: [Item] = [], bytes: UInt64 = 0, skipped: UInt64 = 0,
        caches: [Candidate] = [], root: String = "/fixture", device: UInt64 = 1,
        inode: UInt64 = 2, complete: Bool = true, status: String = "ok"
    ) -> ScanReport {
        ScanReport(
            status: status, message: "", root: root, rootDevice: device, rootInode: inode,
            files: 0, folders: 0, bytes: bytes, logical: bytes, skipped: skipped, complete: complete,
            warnings: [], items: items, largeFiles: [], candidates: caches)
    }

    private func folder(_ path: String, _ bytes: UInt64, files: UInt64 = 1, children: [Item] = []) -> Item {
        Item(path: path, bytes: bytes, logical: bytes, files: files, directory: true, children: children)
    }

    @Test func usesWholeReportForNetAndKeepsOverlappingScopesSeparate() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let before = Sample.report(now: now)
        let after = Sample.report(now: now, removed: Set(before.candidates.filter(\.eligible).map(\.path)))
        let result = try #require(FolderChanges(earlier: before, later: after))
        #expect(result.netAllocation == -8_600_000_000)
        #expect(result.folders.map(\.path) == ["Harbor", "Archive/Orbit"])
        #expect(result.folders.map(\.delta) == [-6_200_000_000, -2_400_000_000])
        #expect(result.caches.count == 2)
        #expect(result.caches.allSatisfy { $0.delta == nil && $0.after == nil })
        let restored = try #require(FolderChanges(earlier: after, later: before))
        #expect(restored.caches.allSatisfy { $0.before == nil && $0.after != nil && $0.delta == nil })
    }

    @Test func tracksCacheGrowthAtAnExactPathAndReportsDetailsOnly() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let base = Sample.report(now: now)
        let changed = Sample.report(now: now, changed: true)
        let metadata = try #require(FolderChanges(earlier: base, later: changed))
        #expect(metadata.netAllocation == 0)
        #expect(metadata.folders.isEmpty)
        #expect(metadata.caches.map(\.path) == ["Archive/Orbit/target/debug/incremental"])
        #expect(metadata.caches.first?.delta == 0)
        #expect(metadata.caches.first?.detail == .reviewEligibility(nowEligible: false))

        func cache(_ path: String, _ bytes: UInt64) -> Candidate {
            Candidate(
                path: path, project: "Orbit", kind: "cargo", bytes: bytes, logical: bytes,
                files: 8, modified: 1, eligible: false, reason: "", fingerprint: "",
                device: 1, inode: 3)
        }
        let path = "Work/Orbit/target/debug/incremental"
        let other = cache("Archive/Orbit/target/debug/incremental", 12)
        let growth = try #require(
            FolderChanges(
                earlier: report(caches: [cache(path, 0), other]),
                later: report(caches: [other, cache(path, 62)])))
        #expect(growth.caches.map(\.path) == [path])
        #expect(growth.caches.first?.delta == 62)
        #expect(growth.caches.first?.cacheKind == "cargo")
        #expect(growth.caches.first?.detail == nil)
    }

    @Test func aFolderBelowTheCutoffIsUnknownEvenWhenBothScansAreComplete() throws {
        let shared = (1..<200).map { folder("folder-\($0)", 50) }
        let result = try #require(
            FolderChanges(
                earlier: report(shared + [folder("old", 20)], bytes: 11_000, skipped: 1),
                later: report(shared + [folder("new", 30)], bytes: 11_002, skipped: 3)
            ))
        #expect(result.netAllocation == 2)
        #expect(result.folders.map(\.path) == ["new", "old"])
        #expect(result.folders.map(\.before) == [nil, 20])
        #expect(result.folders.map(\.after) == [30, nil])
        #expect(result.folders.allSatisfy { $0.delta == nil })
        #expect(result.folders.allSatisfy { $0.detail == nil })
        #expect(result.skippedBefore == 1 && result.skippedAfter == 3)
    }

    @Test func orderIgnoresFileRowsAndChildListChurn() throws {
        let common = folder("same", 100, children: [folder("same/c", 40)])
        let file = Item(path: "movie", bytes: 2_000, logical: 2_000, files: 1, directory: false)
        let a = report([common, folder("Z", 12), folder("B", 2), folder("A", 12), folder("C", 3)])
        let b = report([
            file, folder("same", 100), folder("B", 12), folder("A", 2), folder("Z", 0),
            folder("C", 3, files: 4), folder("D", 20),
        ])
        let result = try #require(FolderChanges(earlier: a, later: b))
        #expect(result.folders.map(\.path) == ["Z", "A", "B", "D", "C"])
        #expect(result.folders.map(\.delta) == [-12, -10, 10, nil, 0])
        #expect(result.folders.last?.detail == .fileCount(before: 1, after: 4))
        let unchanged = try #require(FolderChanges(earlier: a, later: a))
        #expect(unchanged.folders.isEmpty && unchanged.caches.isEmpty)
    }

    @Test func explainsChangesWithoutConflatingLogicalAndAllocatedBytes() throws {
        let old = folder("Snapshots", 4096)
        let new = Item(path: old.path, bytes: 4096, logical: 1122, files: 1, directory: true)
        let result = try #require(
            FolderChanges(
                earlier: report([old], bytes: 4096),
                later: report([new], bytes: 4096)))
        #expect(result.netAllocation == 0)
        #expect(result.folders.first?.delta == 0)
        #expect(result.folders.first?.detail == .logicalSize(before: 4096, after: 1122))
    }

    @Test func rejectsIncompleteOrUnrelatedObservations() {
        let ok = report()
        for invalid in [
            report(status: "error"), report(status: "cancelled"), report(complete: false),
            report(root: "/other"), report(device: 2), report(inode: 1),
            report([folder("ambiguous", 1), folder("ambiguous", 2)]),
        ] {
            #expect(FolderChanges(earlier: ok, later: invalid) == nil)
            #expect(FolderChanges(earlier: invalid, later: ok) == nil)
        }
    }

    @Test func usesRawPathsAndAvoidsSignedOverflow() throws {
        let composed = "caf\u{e9}"
        let decomposed = "cafe\u{301}"
        let a = report([folder(composed, .max), folder(decomposed, 0)], bytes: .max)
        let b = report([folder(composed, 0), folder(decomposed, 1)], bytes: 1)
        let result = try #require(FolderChanges(earlier: a, later: b))
        #expect(result.folders.map(\.id) == [Data(composed.utf8), Data(decomposed.utf8)])
        #expect(result.folders.map(\.delta) == [-Int128(UInt64.max), 1])
        #expect(result.netAllocation == 1 - Int128(UInt64.max))
        let reverse = try #require(FolderChanges(earlier: b, later: a))
        #expect(reverse.folders.first?.delta == Int128(UInt64.max))
        #expect(FolderChanges(earlier: report(root: composed), later: report(root: decomposed)) == nil)
    }
}
