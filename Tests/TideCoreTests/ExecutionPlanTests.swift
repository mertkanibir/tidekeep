import Foundation
import Testing
@testable import TideCore

enum ExecutionSamples {
    // Foundation can shorten /private/var to /var, which is itself a symlink.
    static var temporaryDirectory: URL {
        let temp = FileManager.default.temporaryDirectory
        guard let path = realpath(temp.path, nil) else { return temp }
        defer { free(path) }
        return URL(filePath: String(cString: path), directoryHint: .isDirectory)
    }

    static let root = URL(filePath: "/Synthetic/Work")
    static func cargo(
        _ path: String = "Orbit/target/debug/incremental", inode: UInt64 = 7,
        bytes: UInt64 = 128, fingerprint: String = "inventory-A",
        modified: Int64 = 1_500_000_000, kind: String = "cargo", eligible: Bool = true,
        device: UInt64 = 42
    ) -> Candidate {
        Candidate(
            path: path, project: "Orbit", kind: kind,
            bytes: bytes, logical: 122, files: 3, modified: modified,
            eligible: eligible, reason: "Example", fingerprint: fingerprint, device: device, inode: inode
        )
    }

    static func report(
        _ candidates: [Candidate], root: URL = root,
        device: UInt64 = 42, inode: UInt64 = 2, complete: Bool = true
    ) -> ScanReport {
        ScanReport(
            status: "ok", message: "", root: root.path, rootDevice: device, rootInode: inode,
            files: 10, folders: 12, bytes: 1_000, logical: 2_000,
            skipped: 0, complete: complete, warnings: [], items: [], largeFiles: [], candidates: candidates
        )
    }

    static func plan(
        _ items: [Candidate], observed: [Candidate]? = nil, pinned: Set<String> = []
    ) throws -> CleanupPlan {
        try CleanupPlan(
            root: root, report: report(observed ?? items), selected: items, revision: 1,
            protectedPaths: pinned
        )
    }
}

struct ExecutionPlanTests {
    typealias Sample = ExecutionSamples

    @Test func requiresExplicitCompleteSelection() throws {
        let item = Sample.cargo()
        #expect(throws: CleanupError.empty) { try Sample.plan([]) }
        #expect(throws: CleanupError.unapproved) { try Sample.plan([item], observed: []) }
        #expect(throws: CleanupError.unapproved) {
            try Sample.plan([item], observed: [Sample.cargo(fingerprint: "inventory-B")])
        }
        #expect(throws: CleanupError.unapproved) { try Sample.plan([item], observed: [item, item]) }
        #expect(throws: CleanupError.incomplete) {
            try CleanupPlan(
                root: Sample.root, report: Sample.report([item], complete: false),
                selected: [item], revision: 1
            )
        }
        let plan = try Sample.plan([item])
        #expect(plan.selected == [item])
        try plan.checkLifetime(1)
        #expect(throws: CleanupError.changed) { try plan.checkLifetime(2) }
    }

    @Test func pathAndEligibilityAreIndependentOfLabels() throws {
        let suffix = "/target/debug/incremental"
        for item in [
            Sample.cargo("../Outside" + suffix),
            Sample.cargo("/Other" + suffix),
            Sample.cargo("Orbit//nested" + suffix),
            Sample.cargo("Orbit/./nested" + suffix),
            Sample.cargo("Orbit/\0ignore" + suffix),
            Sample.cargo("Orbit\nname" + suffix),
            Sample.cargo("Orbit"),
            Sample.cargo(""),
            Sample.cargo(fingerprint: ""),
            Sample.cargo(modified: Int64.max),
            Sample.cargo(modified: 0),
            Sample.cargo(kind: "node"),
            Sample.cargo(eligible: false),
            Sample.cargo(device: 52),
        ] {
            #expect(throws: CleanupError.unsupported) { try Sample.plan([item]) }
        }
    }

    @Test func neverTreatsCanonicallyEquivalentPathBytesAsTheSameApproval() {
        let a = Sample.cargo("Café/target/debug/incremental")
        let b = Sample.cargo("Cafe\u{0301}/target/debug/incremental")
        #expect(a.path == b.path)
        #expect(throws: CleanupError.unapproved) { try Sample.plan([a], observed: [b]) }
    }

    @Test func onlyEligibleExactPythonCachesCanBeApproved() throws {
        let path = "Orbit/__pycache__"
        let item = Sample.cargo(path, kind: "pythonBytecode")
        _ = try Sample.plan([item])
        for pin in ["Orbit", path, path + "/mod.cpython-311.pyc"] {
            #expect(throws: CleanupError.protected) { try Sample.plan([item], pinned: [pin]) }
        }
        for unsupported in [
            Sample.cargo(path, kind: "python"),
            Sample.cargo(path, kind: "cargo"),
            Sample.cargo(path, kind: "pythonBytecode", eligible: false),
            Sample.cargo(path, modified: Int64(Date().timeIntervalSince1970), kind: "pythonBytecode"),
            Sample.cargo("Orbit/.venv", kind: "pythonBytecode"),
            Sample.cargo("Orbit/other__pycache__", kind: "pythonBytecode"),
            Sample.cargo("Orbit/__PYCACHE__", kind: "pythonBytecode"),
            Sample.cargo("Orbit/__pycache__/mod.cpython-311.pyc", kind: "pythonBytecode"),
            Sample.cargo(kind: "pythonBytecode"),
        ] {
            #expect(throws: CleanupError.unsupported) { try Sample.plan([unsupported]) }
        }
    }

    @Test func respectsProtectedParentsDescendantsAndExactComponents() throws {
        let item = Sample.cargo()
        for pin in ["Orbit", "ORBIT", item.path, item.path + "/session", "../bad-pin"] {
            #expect(throws: CleanupError.protected) { try Sample.plan([item], pinned: [pin]) }
        }
        _ = try Sample.plan([item], pinned: ["Orbit-Old", "Or", "Other/Orbit"])
    }

    @Test func rejectsOverlappingIdentitiesAndCheckedSumOverflow() {
        let item = Sample.cargo()
        let child = Sample.cargo(item.path + "/Nested/target/debug/incremental", inode: 8)
        let alias = Sample.cargo("Other/target/debug/incremental")
        let large = Sample.cargo("Big/target/debug/incremental", inode: 8, bytes: .max)
        #expect(throws: CleanupError.overlap) { try Sample.plan([child, item]) }
        #expect(throws: CleanupError.overlap) { try Sample.plan([item, alias]) }
        #expect(throws: CleanupError.overlap) { try Sample.plan([item, item], observed: [item]) }
        #expect(throws: CleanupError.invalidSize) { try Sample.plan([item, large]) }
    }
}
