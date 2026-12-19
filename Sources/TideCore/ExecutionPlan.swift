import Foundation
import Synchronization

/// The only values that survive a launch. No file names, project names, or paths.
public enum CleanupState: String, Sendable, Codable, Hashable {
    case moved, skipped, failed, uncertain
}

public struct CleanupOutcome: Identifiable, Sendable, Codable, Hashable {
    /// The offset in CleanupPlan.selected, valid for this receipt only.
    public let id: Int
    public let kind: String
    public let bytes: UInt64
    public let state: CleanupState
    public let detail: String
}

public struct CleanupReceipt: Identifiable, Sendable, Codable, Hashable {
    public let id: UUID
    public let createdAt: Date
    public let items: [CleanupOutcome]

    public var movedCount: Int { items.count(where: { $0.state == .moved }) }
    /// Estimated allocation moved, never a claim about free space.
    public var movedBytes: UInt64 {
        items.filter { $0.state == .moved }.reduce(0) { $0 + $1.bytes }
    }
    public var needsReview: Bool { items.contains { $0.state != .moved } }
}

public enum CleanupError: Error, Sendable, LocalizedError, Equatable {
    case invalidRoot, incomplete, empty, unapproved, unsupported, protected, overlap
    case invalidSize, expired, changed, busy, used, journal, unavailable, interrupted, cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidRoot: "The selected location changed. Choose it again."
        case .incomplete: "The scan was incomplete. Try a smaller folder."
        case .empty: "Select a cache to review."
        case .unapproved: "This cache is outside the approved selection."
        case .unsupported: "This cache needs manual review in Finder."
        case .protected: "Protected items cannot be moved."
        case .overlap: "The selection contains duplicate or overlapping items."
        case .invalidSize: "The selected size could not be verified."
        case .expired: "Approval expired. Review the selection again."
        case .changed: "The scan or selection changed. Review the new results."
        case .busy: "A cleanup is already in progress."
        case .used: "This approval has already been used."
        case .journal: "Could not save the cleanup record. Check Activity and Trash before trying again."
        case .unavailable: "The folder is no longer available for safe cleanup."
        case .interrupted: "The move could not be confirmed. Check Trash and the original folder."
        case .cancelled: "Cleanup was cancelled."
        }
    }
}

/// A single-use, short-lived snapshot. Never persist or replay this structure.
/// Increment revision whenever the selection, grant, pins, or policy change.
public struct CleanupPlan: Sendable, Identifiable {
    private final class Approval: Sendable {
        let used = Mutex(false)
    }
    private let approval = Approval()
    public let id: UUID
    public let selected: [Candidate]
    public let createdAt: Date
    let root: URL
    let rootDevice: UInt64
    let rootInode: UInt64
    let revision: UInt64
    let protectedPaths: Set<String>
    let deadline: ContinuousClock.Instant

    public init(
        root: URL,
        report: ScanReport,
        selected: [Candidate],
        revision: UInt64,
        protectedPaths: Set<String> = []
    ) throws {
        let now = Date()
        guard !selected.isEmpty else { throw CleanupError.empty }
        guard report.status == "ok", report.complete else { throw CleanupError.incomplete }
        guard root.isFileURL, root.host == nil || root.host == "" || root.host == "localhost",
            root.path.utf8.elementsEqual(report.root.utf8),
            report.rootInode != 0,
            report.root != NSHomeDirectory(), report.root.hasPrefix("/"),
            Self.validPath(String(report.root.dropFirst()))
        else { throw CleanupError.invalidRoot }
        guard protectedPaths.allSatisfy(Self.validPath) else { throw CleanupError.protected }

        let observed = Dictionary(grouping: report.candidates, by: \.path)
        var paths = Set<String>()
        var inodes = Set<UInt64>()
        var total: UInt64 = 0
        for item in selected {
            guard let matches = observed[item.path], matches.count == 1,
                let match = matches.first, Self.exact(match, item)
            else { throw CleanupError.unapproved }
            guard Self.validPath(item.path), item.device == report.rootDevice, item.inode != 0,
                item.inode != report.rootInode, Self.supported(item, root: root),
                Self.quiet(item, now: now)
            else { throw CleanupError.unsupported }
            guard !Self.protected(item, paths: protectedPaths) else { throw CleanupError.protected }
            guard paths.insert(item.path.lowercased()).inserted, inodes.insert(item.inode).inserted
            else { throw CleanupError.overlap }
            let sum = total.addingReportingOverflow(item.bytes)
            guard !sum.overflow else { throw CleanupError.invalidSize }
            total = sum.partialValue
        }
        for path in paths {
            var parts = path.split(separator: "/")
            while parts.count > 1 {
                parts.removeLast()
                if paths.contains(parts.joined(separator: "/")) { throw CleanupError.overlap }
            }
        }

        id = UUID()
        createdAt = now
        deadline = .now.advanced(by: .seconds(300))
        self.root = root
        rootDevice = report.rootDevice
        rootInode = report.rootInode
        self.selected = selected
        self.revision = revision
        self.protectedPaths = protectedPaths
    }

    /// All value copies share one spendable approval, including across executor instances.
    func consume() throws {
        try approval.used.withLock { used in
            guard !used else { throw CleanupError.used }
            used = true
        }
    }

    /// Presentation only. Execution still checks both clocks at every boundary.
    public var remainingSeconds: Int {
        remaining(at: Date(), instant: ContinuousClock.now)
    }

    func remaining(at wallTime: Date, instant: ContinuousClock.Instant) -> Int {
        let elapsed = wallTime.timeIntervalSince(createdAt)
        guard (0..<300).contains(elapsed), instant < deadline else { return 0 }
        let parts = instant.duration(to: deadline).components
        let continuous = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        return Int(min(300 - elapsed, continuous).rounded(.up))
    }

    func checkLifetime(_ current: UInt64) throws {
        guard !Task.isCancelled else { throw CleanupError.cancelled }
        guard current == revision else { throw CleanupError.changed }
        guard ContinuousClock.now < deadline, (0..<300).contains(Date().timeIntervalSince(createdAt))
        else { throw CleanupError.expired }
    }

    func matches(_ report: ScanReport) -> Bool {
        root.path.utf8.elementsEqual(report.root.utf8)
            && report.rootDevice == rootDevice && report.rootInode == rootInode
    }

    private static func validPath(_ path: String) -> Bool {
        guard !path.isEmpty,
            path.rangeOfCharacter(from: .controlCharacters) == nil,
            !path.contains("\\")
        else { return false }
        // A combining mark can join "/" into a larger Swift Character.
        // Pins and descriptor walks must see every POSIX component boundary.
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".." && !$0.utf8.contains(0x2f)
        }
    }

    static func exact(_ a: Candidate, _ b: Candidate) -> Bool {
        a == b && a.path.utf8.elementsEqual(b.path.utf8)
    }

    private static let pythonExclusions: Set<String> = [
        ".venv", "venv", "site-packages", "dist-packages", ".tox", ".nox", ".eggs",
        ".conda", "__pypackages__", "__pycache__", ".build", "node_modules",
    ]

    // The read-only planner can check a relative row alone. Approval and
    // execution additionally check the selected root for environment paths.
    static func supported(_ item: Candidate, root: URL? = nil) -> Bool {
        guard item.eligible, item.files > 0, !item.fingerprint.isEmpty,
            validPath(item.path)
        else { return false }
        let components = item.path.split(separator: "/")
        switch item.kind {
        case "cargo":
            return components.suffix(3).elementsEqual(["target", "debug", "incremental"])
        case "pythonBytecode":
            // Bound the summary before approval. Rust enforces each file's
            // limits, the exact inventory and the matching adjacent sources.
            let digest = item.fingerprint
            guard components.last == "__pycache__", item.bytes > 0, item.files <= 256,
                item.logical >= item.files * 96,
                item.logical <= min(16 << 20, item.files * (1 << 20)),
                digest.utf8.count == 64,
                digest.allSatisfy({ $0.isASCII && $0.isHexDigit && !$0.isUppercase })
            else { return false }
            // A user can select the environment itself or a folder below it.
            let path = root.map { $0.path + "/" + item.path } ?? item.path
            return !path.split(separator: "/").dropLast().contains {
                pythonExclusions.contains($0.lowercased())
            }
        default:
            return false
        }
    }

    static func quiet(_ item: Candidate, now: Date) -> Bool {
        item.modified > 0 && Double(item.modified) <= now.timeIntervalSince1970 - 14 * 86_400
    }

    static func protected(_ item: Candidate, paths: Set<String>) -> Bool {
        let path = item.path.lowercased()
        return paths.contains {
            let pin = $0.lowercased()
            return pin == path || pin.hasPrefix(path + "/") || path.hasPrefix(pin + "/")
        }
    }
}
