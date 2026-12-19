import CryptoKit
import Darwin
import Foundation

/// Equal bytes in the regular file's data fork, at comparison time only.
/// Extended attributes, resource forks and the role of each path can differ.
public struct ContentGroup: Identifiable, Sendable, Hashable {
    public var id: String { items[0].path }
    public var logicalBytes: UInt64 { items[0].logical }
    public let items: [Item]
}

public struct ComparisonReport: Sendable, Hashable {
    public let groups: [ContentGroup]
    /// At most 100 large-file rows from this scan.
    public let considered: Int
    /// Files hashed successfully, minus invalidated matches.
    public let compared: Int
    /// Unsupported, unreadable or changed items. Unique lengths do not count.
    public let skipped: Int
    /// Rows with no possible same-length peer. No content was read for these.
    public var unpaired: Int { considered - compared - skipped }
}

public enum ContentComparisonError: Error, LocalizedError, Sendable {
    case locationChanged, localOnly

    public var errorDescription: String? {
        switch self {
        case .locationChanged: "This folder changed or is unavailable. Scan it again."
        case .localOnly: "Tidekeep couldn’t enable local-only reads. No files were compared."
        }
    }
}

public enum ContentComparison {
    /// Invoke only in response to an explicit request. Keep the original folder
    /// grant open until this call returns. The progress callback receives the
    /// attempted and total same-length files, before final byte comparisons.
    public static func compare(
        _ report: ScanReport,
        onProgress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }
    ) async throws -> ComparisonReport {
        try Task.checkCancellation()
        let work = Task.detached(priority: .utility) {
            try compareLocally(report, onProgress: onProgress)
        }
        return try await withTaskCancellationHandler {
            let result = try await work.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            work.cancel()
        }
    }

    /// No suspension is allowed while this worker has a thread-specific policy.
    private static func compareLocally(
        _ report: ScanReport, onProgress: @Sendable (Int, Int) -> Void
    ) throws -> ComparisonReport {
        let kind = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES
        let scope = IOPOL_SCOPE_THREAD
        let prior = getiopolicy_np(kind, scope)
        guard prior >= 0,
              setiopolicy_np(kind, scope, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0
        else { throw ContentComparisonError.localOnly }
        defer { _ = setiopolicy_np(kind, scope, prior) }
        guard getiopolicy_np(kind, scope) == IOPOL_MATERIALIZE_DATALESS_FILES_OFF
        else { throw ContentComparisonError.localOnly }

        try Task.checkCancellation()
        let location = try ComparisonRoot(report)
        defer { close(location.fd) }
        let rows = Array(report.largeFiles.prefix(100))
        let names = Dictionary(grouping: rows, by: \.path)
        let identities = Dictionary(grouping: rows, by: \.inode)
        let eligible = rows.filter { item in
            !item.directory && item.files == 1 && item.children.isEmpty
                && item.logical > 0 && item.logical <= UInt64(Int64.max)
                && item.device == report.rootDevice && item.inode != nil
                && item.modified != nil && item.modifiedNs != nil
                && item.changed != nil && item.changedNs != nil
                && names[item.path]?.count == 1 && identities[item.inode]?.count == 1
                && ComparisonRoot.valid(item.path)
        }
        let sizes = Dictionary(grouping: eligible, by: \.logical)
        let candidates = eligible.filter { (sizes[$0.logical]?.count ?? 0) > 1 }
        let unpaired = eligible.count - candidates.count
        var skipped = rows.count - eligible.count
        var buckets: [ContentKey: [Item]] = [:]
        var matches: [[Item]] = []

        onProgress(0, candidates.count)
        // Two bounded buffers regardless of the number or size of the files.
        let left = UnsafeMutableRawBufferPointer.allocate(byteCount: 512 * 1024, alignment: 64)
        let right = UnsafeMutableRawBufferPointer.allocate(byteCount: left.count, alignment: 64)
        defer { left.deallocate(); right.deallocate() }

        for (index, item) in candidates.enumerated() {
            try Task.checkCancellation()
            do {
                let digest = try location.withFile(item) { fd in
                    var hash = SHA256()
                    try chunks(of: item, fd: fd, into: left) { _, bytes in
                        hash.update(bufferPointer: bytes)
                    }
                    return hash.finalize()
                }
                buckets[ContentKey(length: item.logical, hash: digest), default: []].append(item)
            } catch FileIssue.skip {
                skipped += 1
            }
            onProgress(index + 1, candidates.count)
        }

        // A hash is only a filter. Discard a bucket on disagreement or a
        // concurrent change. No deletion plan can be made from these groups.
        for bucket in buckets.values where bucket.count >= 2 {
            try Task.checkCancellation()
            do {
                let first = bucket[0]
                try location.withFile(first) { reference in
                    for item in bucket.dropFirst() {
                        try location.withFile(item) { fd in
                            try chunks(of: first, fd: reference, into: left) { offset, bytes in
                                let other = try readBlock(fd, offset, bytes.count, right)
                                guard memcmp(bytes.baseAddress!, other.baseAddress!, bytes.count) == 0
                                else { throw FileIssue.skip }
                            }
                        }
                    }
                }
                matches.append(bucket)
            } catch FileIssue.skip {
                skipped += bucket.count
            }
        }

        var groups: [ContentGroup] = []
        for bucket in matches {
            do {
                // A named file may have been swapped while comparing another group.
                for item in bucket { try location.withFile(item) { _ in } }
                groups.append(ContentGroup(items: bucket.sorted { $0.path < $1.path }))
            } catch FileIssue.skip {
                skipped += bucket.count
            }
        }
        try Task.checkCancellation()
        let final = try ComparisonRoot(report)
        close(final.fd)
        groups.sort {
            $0.logicalBytes == $1.logicalBytes ? $0.id < $1.id : $0.logicalBytes > $1.logicalBytes
        }
        return ComparisonReport(
            groups: groups, considered: rows.count,
            compared: rows.count - unpaired - skipped, skipped: skipped
        )
    }

    private static func chunks(
        of item: Item, fd: Int32, into buffer: UnsafeMutableRawBufferPointer,
        visit: (Int64, UnsafeRawBufferPointer) throws -> Void
    ) throws {
        var offset: Int64 = 0
        let length = Int64(item.logical)
        while offset < length {
            let count = min(buffer.count, Int(length - offset))
            try visit(offset, readBlock(fd, offset, count, buffer))
            offset += Int64(count)
        }
    }

    private static func readBlock(
        _ fd: Int32, _ offset: Int64, _ count: Int, _ buffer: UnsafeMutableRawBufferPointer
    ) throws -> UnsafeRawBufferPointer {
        var done = 0
        while done < count {
            try Task.checkCancellation()
            let n = pread(fd, buffer.baseAddress!.advanced(by: done), count - done, offset + Int64(done))
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { throw FileIssue.skip }
            done += n
        }
        return UnsafeRawBufferPointer(rebasing: buffer[..<count])
    }
}

private struct ContentKey: Hashable {
    let length: UInt64
    let hash: SHA256.Digest
}

private enum FileIssue: Error { case skip }

private struct ComparisonRoot {
    let fd: Int32
    let device: UInt64

    init(_ scan: ScanReport) throws {
        guard scan.status == "ok", scan.root.hasPrefix("/"), scan.rootInode != 0,
              Self.valid(String(scan.root.dropFirst()))
        else { throw ContentComparisonError.locationChanged }
        let root = open(scan.root, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard root >= 0 else { throw ContentComparisonError.locationChanged }
        var info = stat()
        var volume = statfs()
        guard fstat(root, &info) == 0, Self.local(info, on: scan.rootDevice),
              info.st_ino == scan.rootInode, fstatfs(root, &volume) == 0,
              volume.f_flags & UInt32(MNT_LOCAL) != 0
        else {
            close(root)
            throw ContentComparisonError.locationChanged
        }
        fd = root
        device = scan.rootDevice
    }

    static func valid(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count < 1024,
              path.rangeOfCharacter(from: .controlCharacters) == nil, !path.contains("\\")
        else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { component in
            let name = component.lowercased()
            return !["", ".", "..", "cloudstorage", "mobile documents", "icloud drive",
                     "dropbox", "onedrive"].contains(name)
                && !name.hasPrefix("onedrive - ") && !name.hasPrefix("dropbox (")
                && !name.hasSuffix(".icloud")
        }
    }

    private static func local(_ info: stat, on device: UInt64) -> Bool {
        UInt64(UInt32(bitPattern: info.st_dev)) == device && info.st_ino != 0
            && info.st_flags & UInt32(SF_DATALESS) == 0
    }

    private func matches(_ info: stat, _ item: Item) -> Bool {
        Self.local(info, on: device) && info.st_mode & S_IFMT == S_IFREG
            && info.st_nlink == 1 && info.st_ino == item.inode
            && info.st_size == Int64(item.logical)
            && Int64(info.st_mtimespec.tv_sec) == item.modified && Int64(info.st_mtimespec.tv_nsec) == item.modifiedNs
            && Int64(info.st_ctimespec.tv_sec) == item.changed && Int64(info.st_ctimespec.tv_nsec) == item.changedNs
    }

    /// Walk one already-validated component at a time from the held root.
    /// Never open a known symlink, non-regular entry, placeholder or other volume.
    func withFile<T>(_ item: Item, body: (Int32) throws -> T) throws -> T {
        var parent = fd
        defer { if parent != fd { close(parent) } }
        let components = item.path.split(separator: "/")
        for (index, component) in components.enumerated() {
            try Task.checkCancellation()
            let name = String(component)
            let last = index == components.count - 1
            var entry = stat()
            guard fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0,
                  Self.local(entry, on: device),
                  last ? matches(entry, item) : (entry.st_mode & S_IFMT == S_IFDIR)
            else { throw FileIssue.skip }
            let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NOCTTY | O_NONBLOCK
            let child = openat(parent, name, last ? flags : (flags | O_DIRECTORY))
            guard child >= 0 else { throw FileIssue.skip }
            var opened = stat()
            guard fstat(child, &opened) == 0, Self.local(opened, on: device),
                  entry.st_ino == opened.st_ino
            else {
                close(child)
                throw FileIssue.skip
            }
            if last {
                defer { close(child) }
                guard matches(opened, item) else { throw FileIssue.skip }
                let result = try body(child)
                guard fstat(child, &opened) == 0, matches(opened, item),
                      fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0, matches(entry, item)
                else { throw FileIssue.skip }
                return result
            }
            if parent != fd { close(parent) }
            parent = child
        }
        throw FileIssue.skip
    }
}
