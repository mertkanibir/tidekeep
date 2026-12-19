import CryptoKit
import Foundation

/// The single-value encoding keeps the original v1 base64 wire format.
struct ProtectionDigest: Hashable, Codable, Sendable {
    private let bytes: Data

    init(_ value: String) {
        bytes = Data(SHA256.hash(data: Data(value.utf8)))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        bytes = try container.decode(Data.self)
        guard bytes.count == SHA256.byteCount else { throw ProtectionError.corrupt }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bytes)
    }
}

/// Protect the location and the folder occupying it independently. The stored
/// hashes avoid plaintext location history. They are not encryption.
public struct Protection: Sendable, Hashable, Codable {
    let pathDigest: ProtectionDigest
    let objectDigest: ProtectionDigest

    public init(root: String, candidate: Candidate) {
        self.init(path: root + "/" + candidate.path, device: candidate.device, inode: candidate.inode)
    }

    init(path: String, device: UInt64, inode: UInt64) {
        pathDigest = Self.pathKey(path)
        objectDigest = Self.objectKey(device: device, inode: inode)
    }

    static func pathKey(_ path: String) -> ProtectionDigest {
        ProtectionDigest(path.precomposedStringWithCanonicalMapping.lowercased())
    }

    static func objectKey(device: UInt64, inode: UInt64) -> ProtectionDigest {
        ProtectionDigest("\(device):\(inode)")
    }

    public func covers(_ other: Protection) -> Bool {
        pathDigest == other.pathDigest || objectDigest == other.objectDigest
    }
}

/// Only hashes and a generation are persisted. When a protected cache moves
/// and another takes its place, unpinning one must preserve the other half.
public struct ProtectionSnapshot: Sendable, Equatable, Codable {
    public let generation: UUID
    let pairs: Set<Protection>
    // Unpaired hashes left behind by an explicit partial unpin.
    let paths: Set<ProtectionDigest>
    let objects: Set<ProtectionDigest>

    public var count: Int { pairs.count + paths.count + objects.count }

    init(pairs: Set<Protection>, paths: Set<ProtectionDigest> = [], objects: Set<ProtectionDigest> = []) {
        generation = UUID()
        self.pairs = pairs
        self.paths = paths
        self.objects = objects
    }

    func setting(_ enabled: Bool, for target: Protection) -> Self {
        var pairs = pairs
        var paths = paths
        var objects = objects
        if enabled {
            guard !paths.contains(target.pathDigest), !objects.contains(target.objectDigest),
                !pairs.contains(where: { $0.covers(target) })
            else { return self }
            pairs.insert(target)
        } else {
            paths.remove(target.pathDigest)
            objects.remove(target.objectDigest)
            for pin in self.pairs where pin.covers(target) {
                pairs.remove(pin)
                if pin.pathDigest != target.pathDigest { paths.insert(pin.pathDigest) }
                if pin.objectDigest != target.objectDigest { objects.insert(pin.objectDigest) }
            }
            if pairs == self.pairs && paths == self.paths && objects == self.objects { return self }
        }
        return Self(pairs: pairs, paths: paths, objects: objects)
    }

    public func coverage(in report: ScanReport) throws -> ProtectionCoverage {
        var index = ProtectionIndex()
        return try index.coverage(in: report, pins: self)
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
        let oldKeys = Set(previous.keys)
        let newKeys = Set(next.keys)
        added = newKeys.subtracting(oldKeys).count
        removed = oldKeys.subtracting(newKeys).count
        changed = oldKeys.intersection(newKeys).count { previous[$0] != next[$0] }
        if earlier.complete && later.complete && earlier.rootDevice == later.rootDevice
            && earlier.rootInode == later.rootInode && earlier.root == later.root,
            let a = Int64(exactly: earlier.bytes), let b = Int64(exactly: later.bytes)
        {
            netAllocation = b - a
        } else {
            netAllocation = nil
        }
    }
}
