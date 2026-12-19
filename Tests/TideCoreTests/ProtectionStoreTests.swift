import CryptoKit
import Foundation
import Testing

@testable import TideCore

struct ProtectionStoreTests {
    private let directory = ExecutionSamples.temporaryDirectory.appending(path: UUID().uuidString)
    private var state: URL { directory.appending(path: "pins.json") }
    private let root = ExecutionSamples.root.path
    private let item = ExecutionSamples.cargo("ArchivePrivate")
    private let other = ExecutionSamples.cargo("SecondPrivate", inode: 8)

    @Test func staleWindowsCannotOverwritePinsOrApproveOldSelections() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try ProtectionStore(directory: directory)
        let second = try ProtectionStore(directory: directory)
        let before = try second.load()
        let saved = try first.setProtected(true, root: root, candidate: item, expected: before)
        #expect(saved.generation != before.generation)
        #expect(throws: ProtectionError.changed) { try second.acquireReview(expected: before) }
        #expect(throws: ProtectionError.changed) {
            try second.setProtected(true, root: root, candidate: other, expected: before)
        }
        #expect(try second.load() == saved)
        do {
            let lease = try second.acquireReview(expected: saved)
            #expect(throws: ProtectionError.busy) {
                try first.setProtected(false, root: root, candidate: item, expected: saved)
            }
            try lease.check()
            #expect(try ProtectionStore(directory: directory).load() == saved)
        }

        let reverted = try first.setProtected(false, root: root, candidate: item, expected: saved)
        #expect(reverted.count == before.count)
        #expect(reverted.generation != before.generation)
        #expect(throws: ProtectionError.changed) { try second.acquireReview(expected: before) }
        try second.acquireReview(expected: reverted).check()
    }

    @Test func validLegacyHashesMigrateWithoutStoringNames() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        func hash(_ text: String) -> String { Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString() }
        let bytes = try JSONSerialization.data(withJSONObject: [
            [
                "pathDigest": hash("/synthetic/work/archiveprivate"),
                "objectDigest": hash("42:7"),
            ]
        ])
        let store = try ProtectionStore(directory: directory, legacy: bytes)
        let loaded = try store.load()
        let report = ExecutionSamples.report([item, other])
        let coverage = try loaded.coverage(in: report)
        #expect(coverage.protectedPaths == [item.path])
        #expect(coverage.partialPaths.isEmpty)
        #expect(try ProtectionStore(directory: directory, legacy: bytes).load() == loaded)
        #expect(try ProtectionStore(directory: directory, legacy: ProtectionStore.migrated).load() == loaded)
        let contents = String(decoding: try Data(contentsOf: state), as: UTF8.self)
        #expect(!contents.contains(item.path))
        #expect(!contents.contains(root))
        #expect(!contents.contains("42:7"))
        try FileManager.default.removeItem(at: state)
        #expect(throws: ProtectionError.corrupt) {
            try ProtectionStore(directory: directory, legacy: ProtectionStore.migrated)
        }
    }

    @Test func rejectsUnexpectedLegacyTypesAndInvalidDigestLengths() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var malformed: [Any] = [false, "[]", 3, NSNull(), Data(), Data("{}".utf8), Data("[{}]".utf8)]
        let valid = Data(repeating: 0x01, count: 32).base64EncodedString()
        for key in ["pathDigest", "objectDigest"] {
            for length in [0, 1, 31, 33, 64] {
                var row = ["pathDigest": valid, "objectDigest": valid]
                row[key] = Data(repeating: 0x01, count: length).base64EncodedString()
                malformed.append(try JSONSerialization.data(withJSONObject: [row]))
            }
        }
        for invalid in malformed {
            #expect(throws: ProtectionError.corrupt) {
                try ProtectionStore(directory: directory, legacy: invalid)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: state.path))
    }

    @Test func rejectsRedirectedStateAndSharedStorage() throws {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: directory) }
        let store = try ProtectionStore(directory: directory)
        let before = try store.load()
        let held = directory.appending(path: "original")
        try manager.moveItem(at: state, to: held)
        try manager.createSymbolicLink(at: state, withDestinationURL: held)
        #expect(throws: ProtectionError.unavailable) { try store.load() }
        #expect(throws: ProtectionError.unavailable) {
            try store.setProtected(true, root: root, candidate: item, expected: before)
        }
        try manager.removeItem(at: state)
        try manager.moveItem(at: held, to: state)
        #expect(try store.load() == before)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        #expect(throws: ProtectionError.unavailable) { try store.acquireReview(expected: before) }
    }

    @Test func missingStateAfterRelaunchNeverMeansZeroPins() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ProtectionStore(directory: directory)
        let saved = try store.setProtected(true, root: root, candidate: item, expected: store.load())
        try FileManager.default.removeItem(at: state)
        #expect(throws: ProtectionError.unavailable) { try store.acquireReview(expected: saved) }
        #expect(throws: ProtectionError.corrupt) { try ProtectionStore(directory: directory) }
        #expect(!FileManager.default.fileExists(atPath: state.path))
    }

    @Test func invalidCurrentStoreBlocksReadReviewAndOverwrite() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ProtectionStore(directory: directory)
        let saved = try store.setProtected(true, root: root, candidate: item, expected: store.load())
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: state)) as? [String: Any])
        json["objects"] = [Data([1, 2, 3]).base64EncodedString()]
        let invalid = try JSONSerialization.data(withJSONObject: json)
        do {
            let lease = try store.acquireReview(expected: saved)
            try invalid.write(to: state)
            #expect(throws: ProtectionError.corrupt) { try lease.check() }
        }
        #expect(throws: ProtectionError.corrupt) { try store.load() }
        #expect(throws: ProtectionError.corrupt) { try store.acquireReview(expected: saved) }
        #expect(throws: ProtectionError.corrupt) { try ProtectionStore(directory: directory) }
        #expect(throws: ProtectionError.corrupt) {
            try store.setProtected(false, root: root, candidate: item, expected: saved)
        }
        #expect(try Data(contentsOf: state) == invalid)
    }
}
