import Foundation

/// A comparison of two observations of the same root. The folder and cache
/// lists overlap, so neither list is summed to obtain the change in allocation.
public struct FolderChanges: Sendable {
    public let before: UInt64
    public let after: UInt64
    public let skippedBefore: UInt64
    public let skippedAfter: UInt64
    public let folders: [Row]
    public let caches: [Row]

    // Two UInt64 measurements can differ by more than Int64.max in either direction.
    public var netAllocation: Int128 { Int128(after) - Int128(before) }

    /// Explain a changed observation whose allocated size stayed the same.
    public enum Detail: Equatable, Sendable {
        case fileCount(before: UInt64, after: UInt64)
        case logicalSize(before: UInt64, after: UInt64)
        case reviewEligibility(nowEligible: Bool)
        case metadata
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Data
        public let path: String
        public let cacheKind: String?
        public let project: String?
        public let before: UInt64?
        public let after: UInt64?
        public let detail: Detail?

        /// Missing observations are unknown. In particular, a folder can drop
        /// out of the largest 200 items without changing its size at all.
        public var delta: Int128? {
            guard let before, let after else { return nil }
            return Int128(after) - Int128(before)
        }

        public var largestSize: UInt64 { max(before ?? 0, after ?? 0) }

        private var rank: Int {
            guard let delta else { return 1 }
            return delta == 0 ? 2 : 0
        }

        fileprivate static func precedes(_ a: Self, _ b: Self) -> Bool {
            // Measured differences first, then single observations, then
            // changes in details alone. Break ties by the raw relative path.
            if a.rank != b.rank { return a.rank < b.rank }
            let x = a.delta?.magnitude ?? UInt128(a.largestSize)
            let y = b.delta?.magnitude ?? UInt128(b.largestSize)
            return x == y ? a.id.lexicographicallyPrecedes(b.id) : x > y
        }
    }

    public init?(earlier: ScanReport, later: ScanReport) {
        guard earlier.status == "ok", later.status == "ok", earlier.complete, later.complete,
            earlier.rootDevice == later.rootDevice, earlier.rootInode == later.rootInode,
            earlier.root.utf8.elementsEqual(later.root.utf8),
            let folders = Self.compare(
                earlier.items.filter(\.directory).map(Observation.init),
                later.items.filter(\.directory).map(Observation.init)),
            let caches = Self.compare(
                earlier.candidates.map(Observation.init),
                later.candidates.map(Observation.init))
        else { return nil }
        before = earlier.bytes
        after = later.bytes
        skippedBefore = earlier.skipped
        skippedAfter = later.skipped
        self.folders = folders
        self.caches = caches
    }

    // Top-level directories have a capped child list. Only compare their own
    // measured totals. For caches, also capture eligibility and metadata changes.
    private struct Observation: Equatable {
        let path: String
        let bytes: UInt64
        let logical: UInt64
        let files: UInt64
        let cache: Candidate?

        init(_ item: Item) {
            path = item.path
            bytes = item.bytes
            logical = item.logical
            files = item.files
            cache = nil
        }

        init(_ candidate: Candidate) {
            path = candidate.path
            bytes = candidate.bytes
            logical = candidate.logical
            files = candidate.files
            cache = candidate
        }

        func detail(since previous: Self?) -> Detail? {
            guard let previous, previous.bytes == bytes else { return nil }
            if let cache, previous.cache?.eligible != cache.eligible {
                return .reviewEligibility(nowEligible: cache.eligible)
            }
            if previous.files != files { return .fileCount(before: previous.files, after: files) }
            if previous.logical != logical { return .logicalSize(before: previous.logical, after: logical) }
            return .metadata
        }
    }

    private static func compare(_ old: [Observation], _ new: [Observation]) -> [Row]? {
        // String equality normalizes Unicode. Separate byte-distinct paths,
        // and reject ambiguous reports instead of pairing duplicate rows.
        func index(_ entries: [Observation]) -> [Data: Observation] {
            Dictionary(entries.map { (Data($0.path.utf8), $0) }, uniquingKeysWith: { first, _ in first })
        }
        let previous = index(old)
        let current = index(new)
        guard previous.count == old.count, current.count == new.count else { return nil }

        return Set(previous.keys).union(current.keys).compactMap { key -> Row? in
            let a = previous[key]
            let b = current[key]
            guard a != b, let entry = b ?? a else { return nil }
            return Row(
                id: key, path: entry.path, cacheKind: entry.cache?.kind,
                project: entry.cache?.project, before: a?.bytes, after: b?.bytes,
                detail: b?.detail(since: a))
        }.sorted(by: Row.precedes)
    }
}
