import Foundation
import Synchronization
import Testing

@testable import TideCore

/// Every test builds a disposable project outside the user's projects. We use
/// the actual Rust scanner and native checks but never invoke the Trash API.
private struct ExecutionFixture: Sendable {
    let base: URL
    let root: URL
    let journal: ExecutionJournal
    let plan: CleanupPlan

    init(_ names: [String] = ["Harbor-Private", "Orbit-Private"], python: [String] = []) async throws {
        let base = ExecutionSamples.temporaryDirectory.appending(path: UUID().uuidString)
        let root = base.appending(path: "Work")
        let manager = FileManager.default
        let old = Date(timeIntervalSinceNow: -21 * 86_400)

        do {
            for name in names {
                let project = root.appending(path: name)
                let cache = project.appending(path: "target/debug/incremental")
                let crate = cache.appending(path: "fixture-0000000000000")
                let session = crate.appending(path: "s-0000000000-0000000-0000000000000000000000000")
                try manager.createDirectory(at: session, withIntermediateDirectories: true)
                for (path, value) in [
                    ("Cargo.toml", "[package]\nname = \"fixture\"\nversion = \"0.0.1\""),
                    ("target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55"),
                    ("target/.rustc_info.json", "{\"rustc_fingerprint\":1}"),
                ] {
                    try Data(value.utf8).write(to: project.appending(path: path))
                }
                for name in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
                    let file = session.appending(path: name)
                    try Data(repeating: 1, count: 8192).write(to: file)
                    try manager.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
                }
                for folder in [session, crate, cache] {
                    try manager.setAttributes([.modificationDate: old], ofItemAtPath: folder.path)
                }
            }
            for name in python {
                let project = name.isEmpty ? root : root.appending(path: name)
                try PythonTestModule.entry.write(in: project)
            }

            let report = try await Scanner.scan(root)
            let selected = report.candidates.sorted { $0.path < $1.path }
            #expect(report.complete)
            #expect(selected.count == names.count + python.count)
            #expect(selected.allSatisfy { $0.eligible })
            self.base = base
            self.root = root
            self.journal = try ExecutionJournal(directory: base.appending(path: "Receipts"))
            self.plan = try CleanupPlan(root: root, report: report, selected: selected, revision: 1)
        } catch {
            try? manager.removeItem(at: base)
            throw error
        }
    }

    var mustNotMove: CleanupExecutor {
        CleanupExecutor(journal: journal) { _, _ in
            Issue.record("A blocked item reached the system move boundary")
            return .failed
        }
    }

    func cache(_ index: Int) -> URL {
        root.appending(path: plan.selected[index].path)
    }

    func finish() {
        try? FileManager.default.removeItem(at: base)
    }
}

struct ExecutionTests {
    @Test func reviewsPythonAndCargoTogetherWithoutSelectingAdjacentSourceFiles() async throws {
        let fixture = try await ExecutionFixture(["A"], python: ["B/Code", "C"])
        defer { fixture.finish() }
        let calls = Mutex<[String]>([])
        let executor = CleanupExecutor(journal: fixture.journal) { source, _ in
            calls.withLock { $0.append(source.path) }
            return .moved
        }
        let result = try await executor.execute(fixture.plan) {
            try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        #expect(result.items.map(\.kind) == ["cargo", "pythonBytecode", "pythonBytecode"])
        #expect(result.movedCount == 3)
        #expect(
            calls.withLock { $0 } == [
                fixture.root.path + "/A/target/debug/incremental",
                fixture.root.path + "/B/Code/__pycache__",
                fixture.root.path + "/C/__pycache__",
            ])
        #expect(fixture.plan.selected[1].ancestorInodes?.count == 2)
        #expect(fixture.plan.selected[1].files == 1)
        let files = try FileManager.default.contentsOfDirectory(
            at: fixture.cache(1), includingPropertiesForKeys: nil)
        try #require(files.count == 1)
        #expect(files[0].pathExtension == "pyc")
        let generated = try Data(contentsOf: files[0])
        #expect(fixture.plan.selected[1].logical == UInt64(generated.count))
        let source = fixture.root.appending(path: "B/Code/entry.py")
        #expect(try Data(contentsOf: source) == Data("VALUE = 42\n".utf8))
        #expect(try await executor.history() == [result])
    }

    @Test func sameLengthSourceReplacementBreaksPreflightAndFinalInventory() async throws {
        let fixture = try await ExecutionFixture([], python: [""])
        defer { fixture.finish() }
        let item = fixture.plan.selected[0]
        #expect(item.path == "__pycache__")
        #expect(item.ancestorInodes == [])
        let source = fixture.root.appending(path: "entry.py")
        let manager = FileManager.default
        let old = try #require(try manager.attributesOfItem(atPath: source.path)[.modificationDate] as? Date)
        try ExecutionAccess.withLocalReads {
            _ = try ExecutionAccess.check(fixture.plan, item: item)
            try ExecutionAccess.checkInventory(fixture.plan, item: item)
        }
        try Data("VALUE = 43\n".utf8).write(to: source, options: .atomic)
        try manager.setAttributes([.modificationDate: old], ofItemAtPath: source.path)
        let changed = try #require(try await Scanner.scan(fixture.root).candidates.first)
        #expect(changed.eligible)
        #expect(changed.inode == item.inode)
        #expect(changed.modified == item.modified)
        #expect(changed.fingerprint != item.fingerprint)
        try ExecutionAccess.withLocalReads {
            #expect(throws: CleanupError.changed) {
                _ = try ExecutionAccess.check(fixture.plan, item: item)
            }
            #expect(throws: CleanupError.changed) {
                try ExecutionAccess.checkInventory(fixture.plan, item: item)
            }
        }
    }

    @Test func lostPythonSourceAfterPreflightScanPreventsFirstCargoMove() async throws {
        let fixture = try await ExecutionFixture(["A"], python: ["B"])
        defer { fixture.finish() }
        let receipt = try await fixture.mustNotMove.execute(fixture.plan) {
            let report = try await Scanner.scan(fixture.root)
            try FileManager.default.removeItem(at: fixture.root.appending(path: "B/entry.py"))
            return report
        } currentRevision: {
            1
        }
        #expect(receipt.items.map(\.state) == [.skipped, .skipped])
        #expect(receipt.items.first?.detail.contains("Another cache could not be verified") == true)
        #expect(receipt.items.last?.detail.contains("Unsupported or changed Python cache") == true)
    }

    @Test func symlinkedSourceAfterFinalScanStopsTheMove() async throws {
        let fixture = try await ExecutionFixture([], python: ["Orbit"])
        defer { fixture.finish() }
        let scans = Mutex(0)
        let receipt = try await fixture.mustNotMove.execute(fixture.plan) {
            let report = try await Scanner.scan(fixture.root)
            let index = scans.withLock {
                $0 += 1
                return $0
            }
            if index == 2 {
                let source = fixture.root.appending(path: "Orbit/entry.py")
                let other = fixture.root.appending(path: "held.py")
                try FileManager.default.moveItem(at: source, to: other)
                try FileManager.default.createSymbolicLink(at: source, withDestinationURL: other)
            }
            return report
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 2)
        #expect(receipt.items.map(\.state) == [.skipped])
        #expect(receipt.items.first?.detail.contains("Unsupported or changed Python cache") == true)
    }

    @Test func localReadsRestoreOriginalThreadPolicyOnThrow() throws {
        let kind = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES
        let scope = IOPOL_SCOPE_THREAD
        let original = getiopolicy_np(kind, scope)
        try ExecutionAccess.withLocalReads {
            #expect(getiopolicy_np(kind, scope) == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
            #expect(throws: CleanupError.changed) {
                try ExecutionAccess.withLocalReads { throw CleanupError.changed }
            }
            #expect(getiopolicy_np(kind, scope) == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        }
        #expect(getiopolicy_np(kind, scope) == original)
    }

    @Test func usesExactSelectionAndJournalsBeforeEveryMove() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let calls = Mutex<[String]>([])
        let scans = Mutex(0)
        let executor = CleanupExecutor(journal: fixture.journal) { source, _ in
            let index = calls.withLock { paths in
                paths.append(source.path)
                return paths.count - 1
            }
            let intent = try? fixture.journal.history().first
            #expect(intent?.items[index].state == .uncertain)
            #expect(intent?.movedCount == index)
            return .moved
        }
        let receipt = try await executor.execute(fixture.plan) {
            scans.withLock { $0 += 1 }
            return try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 3)
        #expect(calls.withLock { $0 } == [fixture.cache(0).path, fixture.cache(1).path])
        #expect(receipt.movedCount == 2)
        #expect(receipt.needsReview == false)
        #expect(receipt.movedBytes == fixture.plan.selected.reduce(0) { $0 + $1.bytes })
        #expect(try await executor.history() == [receipt])
        let text = String(decoding: try JSONEncoder().encode(receipt), as: UTF8.self)
        #expect(!text.contains("Private"))
        #expect(!text.contains(fixture.root.path))
        #expect(!text.contains("incremental"))

        try await executor.clearHistory()
        await #expect(throws: CleanupError.used) {
            try await fixture.mustNotMove.execute(fixture.plan) {
                try await Scanner.scan(fixture.root)
            } currentRevision: {
                1
            }
        }
    }

    @Test func freshBuildBeforePreflightInvalidatesWholeSelection() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        try Data("activity".utf8).write(to: fixture.cache(1).appending(path: "new-file"))
        let receipt = try await fixture.mustNotMove.execute(fixture.plan) {
            try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        #expect(receipt.items.map(\.state) == [.skipped, .skipped])
        #expect(receipt.items[0].detail.contains("Another cache"))
        #expect(receipt.items[1].detail.contains("This cache"))
    }

    @Test func revisionChangeDuringScanStopsEvenWithIdenticalFiles() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let revision = Mutex<UInt64>(1)
        let result = try await fixture.mustNotMove.execute(fixture.plan) {
            let report = try await Scanner.scan(fixture.root)
            revision.withLock { $0 += 1 }
            return report
        } currentRevision: {
            revision.withLock { $0 }
        }
        #expect(result.items.allSatisfy { $0.state == .skipped })
        #expect(result.items.first?.detail == CleanupError.changed.localizedDescription)
    }

    @Test func parentSymlinkSubstitutionAfterFreshScanFailsNativeCheck() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let scans = Mutex(0)
        let result = try await fixture.mustNotMove.execute(fixture.plan) {
            let report = try await Scanner.scan(fixture.root)
            let index = scans.withLock {
                $0 += 1
                return $0
            }
            if index == 2 {
                let parent = fixture.cache(0).deletingLastPathComponent()
                let moved = fixture.base.appending(path: "held")
                try FileManager.default.moveItem(at: parent, to: moved)
                try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: moved)
            }
            return report
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 2)
        #expect(result.items.first?.detail == CleanupError.unavailable.localizedDescription)
        #expect(result.items.allSatisfy { $0.state == .skipped })
    }

    @Test func nestedInsertionAfterFullScanIsCaughtBeforeMove() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let scans = Mutex(0)
        let outcome = try await fixture.mustNotMove.execute(fixture.plan) {
            let result = try await Scanner.scan(fixture.root)
            let index = scans.withLock {
                $0 += 1
                return $0
            }
            if index == 2 {
                // Neither the selected directory's mtime nor its inode changes.
                let nested = fixture.cache(0).appending(path: "fixture-0000000000000/new-source.rs")
                try Data("unexpected".utf8).write(to: nested)
            }
            return result
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 2)
        #expect(outcome.items.allSatisfy { $0.state == .skipped })
        #expect(outcome.items.first?.detail == CleanupError.changed.localizedDescription)
    }

    @Test(arguments: [CleanupState.failed, .uncertain])
    func stopsAtFirstUnsuccessfulMove(_ state: CleanupState) async throws {
        let fixture = try await ExecutionFixture(["A", "B", "C"])
        defer { fixture.finish() }
        let executor = CleanupExecutor(journal: fixture.journal) { url, _ in
            url.path == fixture.cache(0).path ? .moved : state
        }
        let result = try await executor.execute(fixture.plan) {
            try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        #expect(result.items.map(\.state) == [.moved, state, .skipped])
        #expect(result.movedCount == 1)
        #expect(result.needsReview)
    }

    @Test func cancellationStopsAfterCurrentMove() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let executor = CleanupExecutor(journal: fixture.journal) { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return .moved
        }
        let task = Task {
            try await executor.execute(fixture.plan) {
                try await Scanner.scan(fixture.root)
            } currentRevision: {
                1
            }
        }
        let result = try await task.value
        #expect(result.items.map(\.state) == [.moved, .skipped])
        #expect(result.items.last?.detail == CleanupError.cancelled.localizedDescription)
    }

    @Test func windowsCannotCompeteForTheSameBatchOrClearItsHistory() async throws {
        let fixture = try await ExecutionFixture(["Orbit"])
        defer { fixture.finish() }
        let executor = CleanupExecutor(journal: fixture.journal) { _, _ in .moved }
        let secondWindow = fixture.mustNotMove
        let result = try await executor.execute(fixture.plan) {
            await #expect(throws: CleanupError.busy) { try await executor.clearHistory() }
            await #expect(throws: CleanupError.busy) { try await secondWindow.clearHistory() }
            await #expect(throws: CleanupError.busy) {
                try await secondWindow.execute(fixture.plan) {
                    try await Scanner.scan(fixture.root)
                } currentRevision: {
                    1
                }
            }
            return try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        #expect(result.movedCount == 1)
        try await secondWindow.clearHistory()
        #expect(try await executor.history().isEmpty)
    }

    @Test func lostJournalAfterMovePreservesUncertainIntentAndStops() async throws {
        let fixture = try await ExecutionFixture()
        defer { fixture.finish() }
        let directory = fixture.base.appending(path: "Receipts")
        let executor = CleanupExecutor(journal: fixture.journal) { _, _ in
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            return .moved
        }
        await #expect(throws: CleanupError.journal) {
            try await executor.execute(fixture.plan) {
                try await Scanner.scan(fixture.root)
            } currentRevision: {
                1
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let recorded = try await executor.history().first
        #expect(recorded?.items.map(\.state) == [.uncertain, .skipped])
    }
}
