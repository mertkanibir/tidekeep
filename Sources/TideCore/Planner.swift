import Foundation

/// A read-only projection of one scan. All sizes are allocated bytes, never
/// estimates of free capacity. A suggestion conveys no permission to move it.
public struct Planner: Sendable {
    /// All eligible rows in one stable order, independent of checkboxes.
    public let eligible: [Candidate]
    public let selected: [Candidate]
    public let available: [Candidate]
    public let selectedBytes: UInt64
    public let eligibleBytes: UInt64
    public let protectedCount: Int
    public let excludedCount: Int
    public let hasInvalidSelection: Bool
    public let overflowed: Bool
    private let eligibleByAge: [Candidate]
    private let reference: Date
    public enum Order: String, Sendable, CaseIterable {
        case fewest = "Fewest folders"
        case oldest = "Oldest first"
        case smallest = "Smallest first"
    }

    public init(
        report: ScanReport,
        selected: Set<String> = [],
        protectedPaths: Set<String> = [],
        canReview: Bool = true,
        now: Date = Date()
    ) {
        let pins = PathIndex(protectedPaths.map { $0.lowercased() })
        let paths = report.candidates.map { $0.path.lowercased() }
        let inventory = PathIndex(paths)
        let identities = Dictionary(grouping: report.candidates, by: \.inode)
        let enabled =
            canReview && report.status == "ok" && report.complete
            && protectedPaths.allSatisfy(Self.validPath)

        var pinned = 0
        var eligible = [Candidate]()
        var total: UInt64 = 0
        var overflow = false
        for (item, path) in zip(report.candidates, paths) {
            if pins.overlaps(path) {
                pinned += 1
                continue
            }
            guard enabled, !overflow, Self.validPath(item.path),
                item.device == report.rootDevice, item.inode != 0, item.inode != report.rootInode,
                identities[item.inode]?.count == 1, !inventory.overlaps(path, ignoringSelf: true),
                CleanupPlan.supported(item), CleanupPlan.quiet(item, now: now),
                item.bytes > 0 || selected.contains(item.path)
            else { continue }

            // A different Unicode spelling can compare equal as a Swift String.
            // Keep such a stale choice out of both the selection and suggestions.
            if let index = selected.firstIndex(of: item.path),
                !selected[index].utf8.elementsEqual(item.path.utf8)
            {
                continue
            }

            let sum = total.addingReportingOverflow(item.bytes)
            if sum.overflow {
                // A malformed inventory cannot produce a reliable target or a safe subset.
                overflow = true
                eligible.removeAll()
                total = 0
                continue
            }
            total = sum.partialValue
            eligible.append(item)
        }

        eligible.sort {
            if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
            if $0.modified != $1.modified { return $0.modified < $1.modified }
            return $0.path < $1.path
        }
        self.eligible = eligible
        self.selected = eligible.filter { selected.contains($0.path) }
        available = eligible.filter { !selected.contains($0.path) }
        eligibleByAge = available.sorted {
            if $0.modified != $1.modified { return $0.modified < $1.modified }
            return $0.path < $1.path
        }
        reference = now
        selectedBytes = self.selected.reduce(0) { $0 + $1.bytes }
        eligibleBytes = total
        protectedCount = pinned
        excludedCount = report.candidates.count - eligible.count - pinned
        hasInvalidSelection = self.selected.count != selected.count
        overflowed = overflow
    }

    public struct Plan: Sendable, Equatable {
        public let goalBytes: UInt64
        public let selectedBytes: UInt64
        public let suggestions: [Candidate]
        public let totalBytes: UInt64
        public let hitBatchLimit: Bool
        public let ageExcludedCount: Int
        public var suggestedBytes: UInt64 { totalBytes - selectedBytes }
        public var meetsGoal: Bool { totalBytes >= goalBytes }
        public var shortfallBytes: UInt64 { meetsGoal ? 0 : goalBytes - totalBytes }
    }

    /// Preserve existing choices and minimize how many additional caches are
    /// needed. Take the largest while no single remaining cache can close the
    /// gap, then use the smallest sufficient last cache. This is not a global
    /// minimum of excess bytes. Equal sizes favor older caches, then path order.
    public func plan(
        goalBytes: UInt64, maximumCount: Int = .max, minimumDays: Int = 14,
        order: Order = .fewest
    ) -> Plan {
        let slots = max(0, maximumCount) - min(max(0, maximumCount), selected.count)
        let cutoff = reference.timeIntervalSince1970 - Double(max(14, minimumDays)) * 86_400
        let ranking: [Candidate]
        switch order {
        case .fewest: ranking = available
        case .oldest: ranking = eligibleByAge
        case .smallest: ranking = available.reversed()
        }
        let considered = minimumDays <= 14 ? ranking : ranking.filter { Double($0.modified) <= cutoff }
        var total = selectedBytes
        var suggestions = [Candidate]()
        var lastFit: Candidate?
        for item in considered {
            guard total < goalBytes, suggestions.count < slots else { break }
            if order != .fewest {
                suggestions.append(item)
                total += item.bytes
                continue
            }
            if item.bytes >= goalBytes - total {
                if lastFit?.bytes != item.bytes { lastFit = item }
            } else if lastFit != nil {
                break
            } else {
                suggestions.append(item)
                total += item.bytes
            }
        }
        if let lastFit {
            suggestions.append(lastFit)
            total += lastFit.bytes
        }
        return Plan(
            goalBytes: goalBytes, selectedBytes: selectedBytes,
            suggestions: suggestions, totalBytes: total,
            hitBatchLimit: total < goalBytes && suggestions.count == slots && considered.count > slots,
            ageExcludedCount: available.count - considered.count)
    }

    // Mirror CleanupPlan's relative path checks without constructing an approval.
    private static func validPath(_ path: String) -> Bool {
        !path.isEmpty && !path.contains("\\") && path.rangeOfCharacter(from: .controlCharacters) == nil
            && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                !$0.isEmpty && $0 != "." && $0 != ".."
            }
    }

    /// Index whole path components so a large pin set never requires a scan
    /// for every candidate. Match parents, descendants and exact paths.
    private struct PathIndex {
        private var counts: [Substring: Int] = [:]
        private var parents = Set<Substring>()

        init(_ paths: [String]) {
            for path in paths {
                counts[path[...], default: 0] += 1
                for separator in path.indices where path[separator] == "/" {
                    parents.insert(path[..<separator])
                }
            }
        }

        func overlaps(_ path: String, ignoringSelf: Bool = false) -> Bool {
            guard !counts.isEmpty else { return false }
            if counts[path[...], default: 0] > (ignoringSelf ? 1 : 0) || parents.contains(path[...]) {
                return true
            }
            for separator in path.indices where path[separator] == "/" {
                if counts[path[..<separator]] != nil { return true }
            }
            return false
        }
    }
}
