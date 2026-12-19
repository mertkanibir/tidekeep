import Darwin
import Foundation
import Synchronization
import Testing
import TideCore

private struct ComparisonFixture {
    let base: URL
    let root: URL

    init() throws {
        let temporary = FileManager.default.temporaryDirectory
        guard let path = realpath(temporary.path, nil) else { throw CocoaError(.fileReadUnknown) }
        defer { free(path) }
        base = URL(filePath: String(cString: path)).appendingPathComponent(UUID().uuidString)
        root = base.appendingPathComponent("Fixtures")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func path(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    func write(_ relative: String, _ data: Data) throws {
        let url = path(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url)
    }

    func clean() { try? FileManager.default.removeItem(at: base) }
}

struct ContentComparisonTests {
    @Test func sameLengthsNeedEqualBytesAcrossMultipleBlocks() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let size = (1 << 20) + 19
        let sample = Data(repeating: 17, count: size)
        for name in ["a", "b", "Harbor/海"] { try fixture.write(name, sample) }
        var changed = sample
        changed[size - 1] = 18
        try fixture.write("almost", changed)
        try fixture.write("other", Data("Wharf".utf8))
        try fixture.write("twin", Data("Wharf".utf8))
        try fixture.write("odd", Data("Tide".utf8))
        let scan = try await Scanner.scan(fixture.root)

        // Singletons must be pruned by size, without opening the missing path.
        try FileManager.default.removeItem(at: fixture.path("odd"))
        let progress = Mutex<[Int]>([])
        let result = try await ContentComparison.compare(scan) { done, total in
            #expect(total == 6)
            #expect(
                getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
                    == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
            progress.withLock { $0.append(done) }
        }
        #expect(progress.withLock { $0 } == Array(0...6))
        #expect(result.considered == 7)
        #expect(result.compared == 6)
        #expect(result.unpaired == 1)
        #expect(result.skipped == 0)
        #expect(result.groups.map(\.logicalBytes) == [UInt64(size), 5])
        #expect(result.groups.first?.items.map(\.path) == ["Harbor/海", "a", "b"])
        #expect(result.groups.last?.items.map(\.path) == ["other", "twin"])
        #expect(try Data(contentsOf: fixture.path("a")) == sample)
        #expect(try Data(contentsOf: fixture.path("almost")) == changed)
    }

    @Test func replacementAtSamePathAndLengthInvalidatesIdentity() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let data = Data("same".utf8)
        try fixture.write("a", data)
        try fixture.write("b", data)
        let scan = try await Scanner.scan(fixture.root)
        try data.write(to: fixture.path("a"), options: .atomic)
        let result = try await ContentComparison.compare(scan)
        #expect(result.groups.isEmpty)
        #expect(result.skipped == 1)
    }

    @Test func detectsReplacementBetweenDigestAndByteComparison() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let sample = Data("same".utf8)
        try fixture.write("a", sample)
        try fixture.write("b", sample)
        let scan = try await Scanner.scan(fixture.root)
        let destination = fixture.path("b")
        let result = try await ContentComparison.compare(scan) { done, total in
            if done == total, done > 0 {
                try? Data("else".utf8).write(to: destination, options: .atomic)
            }
        }
        #expect(try Data(contentsOf: destination) == Data("else".utf8))
        #expect(result.groups.isEmpty)
        #expect(result.skipped == 2)
    }

    @Test func rejectsAnIntermediateLinkToTheOriginalFile() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let sample = Data("local".utf8)
        try fixture.write("Carina/file", sample)
        try fixture.write("sibling", sample)
        let scan = try await Scanner.scan(fixture.root)
        let displaced = fixture.base.appendingPathComponent("outside")
        let original = fixture.path("Carina")
        try FileManager.default.moveItem(at: original, to: displaced)
        try FileManager.default.createSymbolicLink(at: original, withDestinationURL: displaced)
        let result = try await ContentComparison.compare(scan)
        #expect(result.groups.isEmpty)
        #expect(result.skipped == 1)
    }

    @Test func refusesReplacedRootAndSpecialFiles() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let sample = Data("same".utf8)
        try fixture.write("one", sample)
        try fixture.write("two", sample)
        let scan = try await Scanner.scan(fixture.root)
        let file = fixture.path("two")
        try FileManager.default.removeItem(at: file)
        try #require(mkfifo(file.path, 0o600) == 0)
        let result = try await ContentComparison.compare(scan)
        #expect(result.skipped == 1)
        #expect(result.groups.isEmpty)

        let newName = fixture.base.appendingPathComponent("old")
        try FileManager.default.moveItem(at: fixture.root, to: newName)
        try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: false)
        await #expect(throws: ContentComparisonError.self) {
            _ = try await ContentComparison.compare(scan)
        }
    }

    @Test func hardLinksAreNeverPresentedAsTwoIndependentCopies() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        try fixture.write("one", Data("same".utf8))
        try FileManager.default.linkItem(at: fixture.path("one"), to: fixture.path("two"))
        try fixture.write("three", Data("same".utf8))
        let result = try await ContentComparison.compare(Scanner.scan(fixture.root))
        #expect(result.groups.isEmpty)
        #expect(result.skipped >= 1)
    }

    @Test func comparisonCanBeCancelledDuringHashing() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        for name in ["one", "two", "three"] {
            try fixture.write(name, Data(repeating: 1, count: 600_000))
        }
        let scan = try await Scanner.scan(fixture.root)
        await #expect(throws: CancellationError.self) {
            _ = try await ContentComparison.compare(scan) { done, _ in
                if done == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        // Cancellation must leave the report and directory usable.
        let result = try await ContentComparison.compare(scan)
        #expect(result.groups.first?.items.count == 3)
    }

    @Test func clipsToTheFirstHundredReportedFiles() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let data = Data(repeating: 77, count: 1024)
        for index in 0..<102 { try fixture.write("folder/file-\(index)", data) }
        let scan = try await Scanner.scan(fixture.root)
        #expect(scan.files == 102)
        #expect(scan.largeFiles.count == 100)
        let expanded = scan.replacingRows(scan.largeFiles + scan.largeFiles.prefix(2))
        let result = try await ContentComparison.compare(expanded)
        #expect(result.considered == 100)
        #expect(result.compared == 100)
        #expect(result.groups.count == 1)
        #expect(result.groups.first?.items.count == 100)
    }

    @Test func traversalAndProviderNamesAreRejectedBeforeOpening() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        let sample = Data("private".utf8)
        try fixture.write("Cargo/a", sample)
        try fixture.write("b", sample)
        let scan = try await Scanner.scan(fixture.root)
        let row = try #require(scan.largeFiles.first { $0.path == "Cargo/a" })
        let peer = try #require(scan.largeFiles.first { $0.path == "b" })
        let displaced = fixture.base.appendingPathComponent("displaced")
        try FileManager.default.moveItem(at: fixture.path("Cargo"), to: displaced)
        for path in ["../displaced/a", "CloudStorage/a", "/absolute", "a//b", "a\u{0}x"] {
            let malformed = Item(
                path: path, bytes: row.bytes, logical: row.logical, files: 1, directory: false,
                device: row.device, inode: row.inode, modified: row.modified, modifiedNs: row.modifiedNs,
                changed: row.changed, changedNs: row.changedNs
            )
            let result = try await ContentComparison.compare(scan.replacingRows([malformed, peer]))
            #expect(result.skipped == 1)
            #expect(result.unpaired == 1)
            #expect(result.compared == 0)
            #expect(result.groups.isEmpty)
        }
    }

    @Test func duplicateOrMissingIdentityNeverProducesAMatch() async throws {
        let fixture = try ComparisonFixture()
        defer { fixture.clean() }
        for name in ["a", "b"] { try fixture.write(name, Data("sample".utf8)) }
        let scan = try await Scanner.scan(fixture.root)
        let first = try #require(scan.largeFiles.first)
        let second = try #require(scan.largeFiles.last)
        let missing = Item(
            path: first.path, bytes: first.bytes, logical: first.logical, files: 1, directory: false
        )
        for rows in [[missing, second], [first, first, second]] {
            let result = try await ContentComparison.compare(scan.replacingRows(rows))
            #expect(result.skipped == rows.count - 1)
            #expect(result.unpaired == 1)
            #expect(result.compared == 0)
            #expect(result.groups.isEmpty)
        }
    }
}

extension ScanReport {
    fileprivate func replacingRows(_ rows: [Item]) -> ScanReport {
        ScanReport(
            status: status, message: message, root: root, rootDevice: rootDevice,
            rootInode: rootInode, files: files, folders: folders, bytes: bytes, logical: logical,
            skipped: skipped, complete: complete, warnings: warnings, items: items,
            largeFiles: rows, candidates: candidates
        )
    }
}
