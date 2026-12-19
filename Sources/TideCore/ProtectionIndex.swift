import Foundation

public struct ProtectionCoverage: Sendable, Equatable {
    /// Current candidates to exclude from selection and pass to CleanupPlan.
    public var protectedPaths: Set<String> { directPaths.union(inheritedPaths) }
    /// Candidates matching a saved location or folder identity themselves.
    public fileprivate(set) var directPaths: Set<String> = []
    /// An enclosing folder is pinned. Unpin that folder in its own scan.
    public fileprivate(set) var inheritedPaths: Set<String> = []
    /// A direct match by location or identity alone, typically after a rename.
    /// Unpinning this row preserves the other side even if it is out of scope.
    public fileprivate(set) var partialPaths: Set<String> = []

    public init() {}
}

/// Keep one index per open scan. Reuse its hashes when a pin changes and
/// release it when the grant is closed. No filesystem access is performed.
public struct ProtectionIndex: Sendable {
    private var scan: ScanKeys?

    public init() {}

    public mutating func coverage(in report: ScanReport, pins: ProtectionSnapshot) throws -> ProtectionCoverage
    {
        guard pins.count > 0, !report.candidates.isEmpty else {
            scan = nil
            return .init()
        }
        guard report.status == "ok" else { throw ProtectionError.incomplete }
        if scan?.matches(report) != true { scan = try ScanKeys(report) }
        guard let scan else { throw ProtectionError.incomplete }

        var paths = pins.paths
        var objects = pins.objects
        paths.reserveCapacity(paths.count + pins.pairs.count)
        objects.reserveCapacity(objects.count + pins.pairs.count)
        for pin in pins.pairs {
            paths.insert(pin.pathDigest)
            objects.insert(pin.objectDigest)
        }
        func matches(_ key: Protection) -> Bool {
            paths.contains(key.pathDigest) || objects.contains(key.objectDigest)
        }
        let entireRoot = objects.contains(scan.rootIdentity) || scan.rootPaths.contains(where: paths.contains)
        var result = ProtectionCoverage()
        for (item, row) in zip(report.candidates, scan.rows) {
            if matches(row.target) {
                result.directPaths.insert(item.path)
                if !pins.pairs.contains(row.target) { result.partialPaths.insert(item.path) }
            }
            if entireRoot || row.ancestors.contains(where: matches) {
                result.inheritedPaths.insert(item.path)
            }
        }
        return result
    }

    private struct Row: Sendable {
        let target: Protection
        let ancestors: [Protection]
    }

    private struct ScanKeys: Sendable {
        let root: String
        let device: UInt64
        let inode: UInt64
        let candidates: [Candidate]
        let rootIdentity: ProtectionDigest
        let rootPaths: [ProtectionDigest]
        let rows: [Row]

        func matches(_ report: ScanReport) -> Bool {
            root == report.root && device == report.rootDevice && inode == report.rootInode
                && candidates == report.candidates
        }

        init(_ report: ScanReport) throws {
            guard report.rootInode != 0, report.root.hasPrefix("/") else { throw ProtectionError.incomplete }
            root = report.root
            device = report.rootDevice
            inode = report.rootInode
            candidates = report.candidates
            rootIdentity = Protection.objectKey(device: device, inode: inode)

            // Outside the grant only the spelling of the path is available.
            // Include each complete prefix, up to and including the grant.
            var prefix = ""
            rootPaths = try Protection.components(String(report.root.dropFirst())).map { component in
                prefix += "/" + component
                return Protection.pathKey(prefix)
            }

            // Inside the grant the scanner observed each ancestor's identity
            // on its existing descent, even if it was not itself a cache row.
            var seen = Set<String>()
            rows = try report.candidates.map { item in
                let parts = try Protection.components(item.path)
                let ids = item.ancestorInodes ?? []
                guard item.device == report.rootDevice, item.inode != 0, item.inode != report.rootInode,
                    ids.count == parts.count - 1, !ids.contains(0), !ids.contains(item.inode),
                    !ids.contains(report.rootInode), Set(ids).count == ids.count,
                    seen.insert(item.path).inserted
                else { throw ProtectionError.incomplete }
                var path = report.root
                let parents = zip(parts.dropLast(), ids).map { component, inode in
                    path += "/" + component
                    return Protection(path: path, device: item.device, inode: inode)
                }
                return Row(target: Protection(root: report.root, candidate: item), ancestors: parents)
            }
        }
    }
}

extension Protection {
    static func components(_ relative: String) throws -> [String] {
        guard !relative.isEmpty, !relative.utf8.contains(0x5c),
            !relative.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { throw ProtectionError.incomplete }
        // Split at actual '/' bytes, including before a leading combining mark.
        return try relative.utf8.split(separator: 0x2f, omittingEmptySubsequences: false).map { bytes in
            let part = String(decoding: bytes, as: UTF8.self)
            guard !part.isEmpty, part != ".", part != ".." else { throw ProtectionError.incomplete }
            return part
        }
    }
}
