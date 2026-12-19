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

    static func python(
        _ path: String = "Orbit/src/__pycache__", modified: Int64 = 1_500_000_000,
        kind: String = "pythonBytecode", eligible: Bool = true,
        logical: UInt64 = 130, files: UInt64 = 1,
        fingerprint: String = String(repeating: "a", count: 64)
    ) -> Candidate {
        Candidate(
            path: path, project: "Orbit", kind: kind, bytes: 4_096, logical: logical, files: files,
            modified: modified, eligible: eligible, reason: "Example",
            fingerprint: fingerprint, device: 42, inode: 9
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

    @Test func pythonRequiresAnExactDirectoryKindAndQuietInventory() throws {
        let cache = Sample.python()
        let cargo = Sample.cargo()
        let plan = try Sample.plan([cargo, cache])
        #expect(plan.selected == [cargo, cache])
        _ = try Sample.plan([Sample.python("__pycache__")])
        for item in [
            Sample.python("Orbit/module.py"),
            Sample.python("Orbit/__pycache__/module.py"),
            Sample.python("Orbit/__pycache__/module.cpython-39.pyc"),
            Sample.python("Orbit/old__pycache__"),
            Sample.python("Orbit/.venv"),
            Sample.python("Orbit/__PYCACHE__"),
            Sample.python("Orbit/../__pycache__"),
            Sample.python("Orbit/__pycache__/nested/__pycache__"),
            Sample.python("Orbit/.VENV/lib/__pycache__"),
            Sample.python("Orbit/site-packages/package/__pycache__"),
            Sample.python("Orbit/target/debug/incremental"),
            Sample.python(kind: "cargo"),
            Sample.python(kind: "python"),
            Sample.python(eligible: false),
            Sample.python(modified: Int64(Date().timeIntervalSince1970) - 13 * 86_400),
            Sample.python(logical: 95),
            Sample.python(logical: (1 << 20) + 1),
            Sample.python(logical: (16 << 20) + 1, files: 17),
            Sample.python(logical: 96 * 257, files: 257),
            Sample.python(logical: .max, files: .max),
            Sample.python(fingerprint: "missing"),
            Sample.python(fingerprint: String(repeating: "A", count: 64)),
            Sample.python(fingerprint: String(repeating: "z", count: 64)),
        ] {
            #expect(throws: CleanupError.unsupported) { try Sample.plan([item]) }
        }
        for pin in ["Orbit", "ORBIT/src", cache.path, cache.path + "/module.cpython-39.pyc"] {
            #expect(throws: CleanupError.protected) { try Sample.plan([cache], pinned: [pin]) }
        }
        #expect(throws: CleanupError.incomplete) {
            try CleanupPlan(
                root: Sample.root, report: Sample.report([cache], complete: false),
                selected: [cache], revision: 1
            )
        }
    }

    @Test func pythonExclusionsApplyToTheSelectedRoot() {
        let item = Sample.python("__pycache__")
        for folder in [
            ".venv", "VENV", "site-packages", "dist-packages", "node_modules",
            "__pycache__", ".conda", "__pypackages__",
        ] {
            let root = Sample.root.appending(path: folder + "/subfolder")
            #expect(throws: CleanupError.unsupported) {
                try CleanupPlan(
                    root: root, report: Sample.report([item], root: root), selected: [item], revision: 1
                )
            }
        }
    }

    @Test func aCombiningMarkCannotHideAPathSeparatorOrBypassAPin() {
        // A slash followed by a combining acute accent forms one Swift
        // Character. POSIX still interprets its first byte as a separator.
        let path = "Orbit/\u{0301}nested/"
        let items = [Sample.python(path + "__pycache__"), Sample.cargo(path + "target/debug/incremental")]
        for item in items {
            #expect(throws: CleanupError.unsupported) {
                try Sample.plan([item], pinned: ["Orbit"])
            }
        }
        #expect(throws: CleanupError.protected) {
            try Sample.plan([Sample.python()], pinned: [path + "module.py"])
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

@Test func displayedTimeCannotOutliveEitherApprovalClock() throws {
    let plan = try ExecutionSamples.plan([ExecutionSamples.cargo()])
    let begin = plan.createdAt
    #expect(plan.remaining(at: begin, instant: plan.deadline - .seconds(300)) == 300)
    #expect(plan.remaining(at: begin.addingTimeInterval(100), instant: plan.deadline - .seconds(10)) == 10)
    #expect(plan.remaining(at: begin.addingTimeInterval(291), instant: plan.deadline - .seconds(270)) == 9)
    #expect(plan.remaining(at: begin.addingTimeInterval(-1), instant: plan.deadline - .seconds(250)) == 0)
    #expect(plan.remaining(at: begin.addingTimeInterval(300), instant: plan.deadline - .seconds(10)) == 0)
    #expect(plan.remaining(at: begin, instant: plan.deadline) == 0)
}
