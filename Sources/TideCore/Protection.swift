import CryptoKit
import Foundation

/// Protect both the selected cache path and the object at that path, even if
/// the same folder is later scanned through a different ancestor.
/// The stored hashes avoid plaintext location history. They are not encryption.
public struct Protection: Sendable, Hashable, Codable {
    private let pathDigest: Data
    private let objectDigest: Data

    public init(root: String, candidate: Candidate) {
        let path = (root + "/" + candidate.path).precomposedStringWithCanonicalMapping.lowercased()
        pathDigest = Data(SHA256.hash(data: Data(path.utf8)))
        let object = "\(candidate.device):\(candidate.inode)"
        objectDigest = Data(SHA256.hash(data: Data(object.utf8)))
    }

    public func covers(_ other: Protection) -> Bool {
        pathDigest == other.pathDigest || objectDigest == other.objectDigest
    }
}

public struct ScanDelta: Equatable, Sendable {
    public let added: Int
    public let removed: Int
    public let changed: Int
    public let netAllocation: Int64?

    public init(earlier: ScanReport, later: ScanReport) {
        let previous = Dictionary(grouping: earlier.candidates, by: \.path)
        let next = Dictionary(grouping: later.candidates, by: \.path)
        let oldKeys = Set(previous.keys), newKeys = Set(next.keys)
        added = newKeys.subtracting(oldKeys).count
        removed = oldKeys.subtracting(newKeys).count
        changed = oldKeys.intersection(newKeys).count { previous[$0] != next[$0] }
        if earlier.complete && later.complete && earlier.rootDevice == later.rootDevice &&
            earlier.rootInode == later.rootInode && earlier.root == later.root,
            let a = Int64(exactly: earlier.bytes), let b = Int64(exactly: later.bytes) {
            netAllocation = b - a
        } else {
            netAllocation = nil
        }
    }
}
