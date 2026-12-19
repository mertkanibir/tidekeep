import Foundation
import Synchronization
import Testing

@testable import TideCore

/// Recorded using py_compile.compile(path, dfile=basename, invalidation_mode=
/// py_compile.PycInvalidationMode.TIMESTAMP) at Unix time 1600000000. Live
/// compilation and reimport run separately in Engine/tests/bytecode.rs. The
/// parallel Swift suite needs no interpreter or child processes.
struct PythonTestModule: Sendable {
    let name: String
    let text: String
    let tag: String
    let record: String

    static let sourceDate = Date(timeIntervalSince1970: 1_600_000_000)
    static let cacheDate = sourceDate.addingTimeInterval(86_400)
    static let entry = PythonTestModule(
        name: "entry", text: "VALUE = 42\n", tag: "315",
        record: "Ug4NCgAAAAAAEF5fCwAAAGMAAAAAAAAAAAAAAAABAAAAAAAAAPMMAAAAgAAAAF0qcwBQByEAKQHpKgAA"
            + "ACkB2gVWQUxVRakA8wAAAADaCGVudHJ5LnB52gg8bW9kdWxlPnIGAAAAAQAAAHMKAAAA8QMBAQHYCAqCBXIEAAAA"
    )
    static let sail = PythonTestModule(
        name: "sail", text: "answer = 42\n", tag: "39",
        record: "YQ0NCgAAAAAAEF5fDAAAAOMAAAAAAAAAAAAAAAAAAAAAAQAAAEAAAABzCAAAAGQAWgBkAVMAKQLpKgAA"
            + "AE4pAVoGYW5zd2VyqQByAgAAAHICAAAA2gdzYWlsLnB52gg8bW9kdWxlPgEAAADzAAAAAA=="
    )
    static let tide = PythonTestModule(
        name: "tide", text: "extra = 137\n", tag: "39",
        record: "YQ0NCgAAAAAAEF5fDAAAAOMAAAAAAAAAAAAAAAAAAAAAAQAAAEAAAABzCAAAAGQAWgBkAVMAKQLpiQAA"
            + "AE4pAVoFZXh0cmGpAHICAAAAcgIAAADaB3RpZGUucHnaCDxtb2R1bGU+AQAAAPMAAAAA"
    )

    var filename: String { "\(name).cpython-\(tag).pyc" }

    func write(in project: URL) throws {
        let manager = FileManager.default
        let folder = project.appending(path: "__pycache__")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = project.appending(path: name + ".py")
        try Data(text.utf8).write(to: source)
        try manager.setAttributes([.modificationDate: Self.sourceDate], ofItemAtPath: source.path)
        let file = folder.appending(path: filename)
        let data = try #require(Data(base64Encoded: record))
        try data.write(to: file)
        for url in [file, folder] {
            try manager.setAttributes([.modificationDate: Self.cacheDate], ofItemAtPath: url.path)
        }
    }
}

private struct PythonFixture: Sendable {
    let base = ExecutionSamples.temporaryDirectory.appending(path: UUID().uuidString)
    var root: URL { base.appending(path: "Skiff-Private") }
    var source: URL { root.appending(path: "sail.py") }
    var cache: URL { root.appending(path: "__pycache__") }
    var second: URL { root.appending(path: "extra/__pycache__") }
    var caches: [URL] { [cache, second] }
    let modules = [PythonTestModule.sail, .tide]

    func generate() throws {
        for folder in caches {
            for module in modules { try module.write(in: folder.deletingLastPathComponent()) }
        }
    }

    func plan() async throws -> CleanupPlan {
        let report = try await Scanner.scan(root)
        let candidates = report.candidates.sorted { $0.path < $1.path }
        try #require(report.complete)
        try #require(candidates.map(\.path) == ["__pycache__", "extra/__pycache__"])
        try #require(candidates.allSatisfy { $0.kind == "pythonBytecode" && $0.eligible && $0.files == 2 })
        return try CleanupPlan(root: root, report: report, selected: candidates, revision: 1)
    }

    func executor(
        mover: @escaping CleanupExecutor.Mover = { _, _ in
            Issue.record("Unverified content reached the move boundary")
            return .failed
        }
    ) throws -> CleanupExecutor {
        let journal = try ExecutionJournal(directory: base.appending(path: "Receipts"))
        return CleanupExecutor(journal: journal, mover: mover)
    }

    func finish() { try? FileManager.default.removeItem(at: base) }
}

struct ExecutionPythonTests {
    @Test func onlyReviewedRowsCanStartTheNativeBytecodeCheck() async throws {
        let fixture = PythonFixture()
        defer { fixture.finish() }
        try fixture.generate()
        let report = try await Scanner.scan(fixture.root)
        let rows = report.candidates.sorted { $0.path < $1.path }
        try #require(rows.count == 2 && rows.allSatisfy { $0.eligible })
        let plan = try CleanupPlan(root: fixture.root, report: report, selected: [rows[0]], revision: 1)
        try ExecutionAccess.withLocalReads {
            #expect(throws: CleanupError.unapproved) {
                _ = try ExecutionAccess.check(plan, item: rows[1])
            }
            #expect(throws: CleanupError.unapproved) {
                try ExecutionAccess.checkInventory(plan, item: rows[1])
            }
        }
    }

    @Test func onlyCompiledDirectoriesMoveAndSourceFilesStayInPlace() async throws {
        let fixture = PythonFixture()
        defer { fixture.finish() }
        try fixture.generate()
        let plan = try await fixture.plan()
        let report = try await Scanner.scan(fixture.root)
        let file = fixture.cache.appending(path: PythonTestModule.sail.filename)
        #expect(throws: CleanupError.protected) {
            try CleanupPlan(
                root: fixture.root, report: report, selected: plan.selected, revision: 1,
                protectedPaths: ["__pycache__/" + file.lastPathComponent]
            )
        }

        // Simulate Trash with two exact, private destinations outside the scan.
        let held = [fixture.base.appending(path: "first"), fixture.base.appending(path: "second")]
        let executor = try fixture.executor { url, _ in
            guard let index = fixture.caches.firstIndex(where: { $0.path == url.path }) else {
                Issue.record("Move requested outside the fixture caches")
                return .failed
            }
            do {
                try FileManager.default.moveItem(at: fixture.caches[index], to: held[index])
                return .moved
            } catch {
                Issue.record(error)
                return .failed
            }
        }
        let receipt = try await executor.execute(plan) {
            try await Scanner.scan(fixture.root)
        } currentRevision: {
            1
        }
        try #require(receipt.items.map(\.state) == [.moved, .moved])
        #expect(receipt.items.first?.kind == "pythonBytecode")
        #expect(try await executor.history() == [receipt])
        let text = String(decoding: try JSONEncoder().encode(receipt), as: UTF8.self)
        #expect(!text.contains("Skiff-Private") && !text.contains("__pycache__") && !text.contains("sail"))
        let manager = FileManager.default
        for cache in fixture.caches {
            try #require(!manager.fileExists(atPath: cache.path))
        }
        for (folder, destination) in zip(fixture.caches, held) {
            let names = try manager.contentsOfDirectory(atPath: destination.path).sorted()
            #expect(names == fixture.modules.map(\.filename).sorted())
            for module in fixture.modules {
                let source = folder.deletingLastPathComponent().appending(path: module.name + ".py")
                #expect(try Data(contentsOf: source) == Data(module.text.utf8))
                let moved = try Data(contentsOf: destination.appending(path: module.filename))
                #expect(moved == Data(base64Encoded: module.record))
            }
        }
        let fresh = try await Scanner.scan(fixture.root)
        #expect(fresh.candidates.isEmpty)
    }

    enum Corruption: CaseIterable, Sendable {
        case magic, timestamp, sourceSize, payload, trailingData, wrongModule
    }

    @Test func changedGrantStopsPreflightBeforeReadingTheNextCache() async throws {
        let fixture = PythonFixture()
        defer { fixture.finish() }
        try fixture.generate()
        // A read of the second cache would fail with a format-specific
        // receipt. The revoked grant must stop the batch before that read.
        let file = fixture.second.appending(path: PythonTestModule.sail.filename)
        try Data(repeating: 0, count: 128).write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: PythonTestModule.cacheDate], ofItemAtPath: file.path
        )
        let plan = try await fixture.plan()
        let checks = Mutex(0)
        let receipt = try await fixture.executor().execute(plan) {
            try await Scanner.scan(fixture.root)
        } currentRevision: {
            // The initial scan has two revision checks. Only the first
            // Python row still has the original revision at preflight.
            checks.withLock { count in
                count += 1
                return count <= 3 ? 1 : 2
            }
        }
        #expect(receipt.items.map(\.state) == [.skipped, .skipped])
        #expect(receipt.items.allSatisfy { $0.detail == CleanupError.changed.localizedDescription })
    }

    @Test(arguments: Corruption.allCases)
    func invalidBytecodeInLastCacheBlocksTheEntireBatch(_ damage: Corruption) async throws {
        let fixture = PythonFixture()
        defer { fixture.finish() }
        try fixture.generate()
        let file = fixture.second.appending(path: PythonTestModule.sail.filename)
        var data = try Data(contentsOf: file)
        try #require(data.count > 16)
        switch damage {
        case .magic: data[0] ^= 1
        case .timestamp: data[8] ^= 1
        case .sourceSize: data[12] ^= 1
        case .payload: data[16] = 0
        case .trailingData: data.append(Data("personal notes".utf8))
        case .wrongModule:
            let other = try Data(contentsOf: fixture.second.appending(path: PythonTestModule.tide.filename))
            // Both source lengths and modification times match. The code
            // record itself must refer to the right module.
            try #require(other.prefix(16) == data.prefix(16))
            data = other
        }
        try data.write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: PythonTestModule.cacheDate], ofItemAtPath: file.path)

        // Corrupt the bytes BEFORE approval. The metadata inventory still
        // matches, so the native preflight must stop even the valid first row.
        let plan = try await fixture.plan()
        let scans = Mutex(0)
        let receipt = try await fixture.executor().execute(plan) {
            let report = try await Scanner.scan(fixture.root)
            scans.withLock { $0 += 1 }
            return report
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 1)
        #expect(receipt.items.map(\.state) == [.skipped, .skipped])
        #expect(receipt.items.first?.detail.contains("Another cache could not be verified") == true)
        #expect(receipt.items.last?.detail.contains("Unsupported or changed Python cache") == true)
    }

    enum Change: CaseIterable, Sendable {
        case editedSource, restoredSourceDate, editedBytecode, linkedSource, linkedBytecode
        case extraSource, unknownFile, virtualEnvironment
    }

    @Test(arguments: Change.allCases)
    func changesAfterLastScanPreventMove(_ change: Change) async throws {
        let fixture = PythonFixture()
        defer { fixture.finish() }
        try fixture.generate()
        let plan = try await fixture.plan()
        let scans = Mutex(0)
        let receipt = try await fixture.executor().execute(plan) {
            let report = try await Scanner.scan(fixture.root)
            if scans.withLock({ $0 }) == 1 {
                let manager = FileManager.default
                switch change {
                case .editedSource, .restoredSourceDate:
                    try Data("answer = 43\n".utf8).write(to: fixture.source)
                    if change == .restoredSourceDate {
                        try manager.setAttributes(
                            [.modificationDate: PythonTestModule.sourceDate], ofItemAtPath: fixture.source.path
                        )
                    }
                case .editedBytecode:
                    let file = fixture.cache.appending(path: PythonTestModule.sail.filename)
                    var bytes = try Data(contentsOf: file)
                    bytes[16] = 0
                    try bytes.write(to: file)
                    try manager.setAttributes(
                        [.modificationDate: PythonTestModule.cacheDate], ofItemAtPath: file.path)
                case .linkedSource, .linkedBytecode:
                    let file =
                        change == .linkedSource
                        ? fixture.source
                        : fixture.cache.appending(path: PythonTestModule.sail.filename)
                    let held = fixture.base.appending(path: "held")
                    try manager.moveItem(at: file, to: held)
                    try manager.createSymbolicLink(at: file, withDestinationURL: held)
                case .extraSource, .unknownFile:
                    let file = fixture.cache.appending(path: change == .extraSource ? "keep.py" : "notes.txt")
                    try Data("keep this".utf8).write(to: file)
                    try manager.setAttributes(
                        [.modificationDate: PythonTestModule.cacheDate], ofItemAtPath: file.path)
                case .virtualEnvironment:
                    try Data("home = ./bin\n".utf8).write(to: fixture.root.appending(path: "pyvenv.cfg"))
                }
                if change == .extraSource || change == .unknownFile || change == .linkedBytecode {
                    try manager.setAttributes(
                        [.modificationDate: PythonTestModule.cacheDate], ofItemAtPath: fixture.cache.path
                    )
                }
            }
            scans.withLock { $0 += 1 }
            return report
        } currentRevision: {
            1
        }
        #expect(scans.withLock { $0 } == 2)
        #expect(receipt.items.map(\.state) == [.skipped, .skipped])
        if change == .virtualEnvironment {
            #expect(receipt.items.first?.detail == CleanupError.unsupported.localizedDescription)
        }
    }
}
