import Darwin
import Foundation

public enum ProtectionError: LocalizedError, Equatable, Sendable {
    case busy, changed, unavailable, corrupt, incomplete

    public var errorDescription: String? {
        switch self {
        case .busy: "Another window is using the saved protections. Try again when it finishes."
        case .changed: "The saved protections changed. Review the refreshed selection."
        case .unavailable: "Tidekeep couldn’t access the local protection store."
        case .corrupt: "The saved protections could not be verified. Cleanup is unavailable."
        case .incomplete: "Some folder identities could not be verified. Scan the folder again."
        }
    }
}

/// Every writer compares against the disk snapshot under the same private
/// directory lock. A stale window cannot overwrite someone else's edits.
public struct ProtectionStore: Sendable {
    private static let legacyKey = "protectedCaches.v1"
    static let migrated = Data(#"{"protectionStore":2}"#.utf8)
    private let directory: URL

    public init() throws {
        guard
            let support = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first
        else { throw ProtectionError.unavailable }
        let defaults = UserDefaults.standard
        let old = defaults.object(forKey: Self.legacyKey)
        try self.init(directory: support.appending(path: "Tidekeep/Protections-v2"), legacy: old)
        // Retire the v1 hashes only after verifying the committed v2 data.
        // Older builds fail closed on this marker instead of seeing zero pins.
        if let old = old as? Data, old != Self.migrated {
            defaults.set(Self.migrated, forKey: Self.legacyKey)
        }
    }

    /// Isolated stores never read or write app preferences.
    public init(directory: URL) throws {
        try self.init(directory: directory, legacy: nil)
    }

    init(directory: URL, legacy: Any?) throws {
        self.directory = directory
        var imported: Set<Protection>?
        if let legacy {
            guard let data = legacy as? Data else { throw ProtectionError.corrupt }
            if data != Self.migrated {
                guard let pairs = try? JSONDecoder().decode(Set<Protection>.self, from: data)
                else { throw ProtectionError.corrupt }
                imported = pairs
            }
        }
        guard directory.isFileURL else { throw ProtectionError.unavailable }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch { throw ProtectionError.unavailable }

        let lock = try ProtectionDirectory(directory)
        if try !lock.exists() {
            guard legacy as? Data != Self.migrated else { throw ProtectionError.corrupt }
            try lock.requireWriter()
            // Upgrading a flock can momentarily release the shared lock.
            if try !lock.exists() {
                try lock.initialize(ProtectionSnapshot(pairs: imported ?? []))
                return
            }
        }
        let current = try lock.read()
        if let imported, current.pairs != imported || !current.paths.isEmpty || !current.objects.isEmpty {
            throw ProtectionError.changed
        }
    }

    public func load() throws -> ProtectionSnapshot {
        try ProtectionDirectory(directory).read()
    }

    public func setProtected(
        _ enabled: Bool, root: String, candidate: Candidate, expected: ProtectionSnapshot
    ) throws -> ProtectionSnapshot {
        guard root.hasPrefix("/"), candidate.inode != 0 else { throw ProtectionError.incomplete }
        _ = try Protection.components(String(root.dropFirst()))
        _ = try Protection.components(candidate.path)
        let lock = try ProtectionDirectory(directory)
        try lock.requireWriter()
        guard try lock.read() == expected else { throw ProtectionError.changed }
        let updated = expected.setting(enabled, for: Protection(root: root, candidate: candidate))
        if updated.generation != expected.generation { try lock.commit(updated) }
        return updated
    }

    /// Hold the lease through the full executor call, including suspensions.
    public func acquireReview(expected: ProtectionSnapshot) throws -> ProtectionReviewLease {
        let lease = ProtectionReviewLease(lock: try ProtectionDirectory(directory), expected: expected)
        try lease.check()
        return lease
    }
}

public final class ProtectionReviewLease: Sendable {
    private let lock: ProtectionDirectory
    private let expected: ProtectionSnapshot

    fileprivate init(lock: ProtectionDirectory, expected: ProtectionSnapshot) {
        self.lock = lock
        self.expected = expected
    }

    public func check() throws {
        guard try lock.read() == expected else { throw ProtectionError.changed }
    }
}

/// Use a stable directory descriptor for flock, reads and atomic replacement.
/// The kernel releases the lease on close or process exit.
private final class ProtectionDirectory: Sendable {
    private static let file = "pins.json"
    private static let byteLimit = 16 * 1024 * 1024
    private let fd: Int32
    private let path: String

    init(_ directory: URL) throws {
        path = directory.path
        fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw ProtectionError.unavailable }
        try acquire(LOCK_SH)
        try validate()
    }

    deinit { close(fd) }

    func requireWriter() throws { try acquire(LOCK_EX) }

    private func acquire(_ mode: Int32) throws {
        guard flock(fd, mode | LOCK_NB) == 0 else {
            throw errno == EWOULDBLOCK ? ProtectionError.busy : ProtectionError.unavailable
        }
    }

    private func validate() throws {
        var info = stat()
        var current = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
            lstat(path, &current) == 0, info.st_dev == current.st_dev, info.st_ino == current.st_ino
        else { throw ProtectionError.unavailable }
    }

    func exists() throws -> Bool {
        var info = stat()
        if fstatat(fd, Self.file, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        guard errno == ENOENT else { throw ProtectionError.unavailable }
        return false
    }

    func read() throws -> ProtectionSnapshot {
        try validate()
        let input = openat(fd, Self.file, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard input >= 0 else { throw ProtectionError.unavailable }
        defer { close(input) }
        var info = stat()
        guard fstat(input, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_uid == geteuid(), info.st_mode & 0o077 == 0, info.st_nlink == 1,
            info.st_size > 0, info.st_size <= Self.byteLimit
        else { throw ProtectionError.corrupt }
        let handle = FileHandle(fileDescriptor: input, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
            let snapshot = try? JSONDecoder().decode(ProtectionSnapshot.self, from: data)
        else { throw ProtectionError.corrupt }
        return snapshot
    }

    /// Distinguish a fresh install from a missing state file on later
    /// launches, including installations that never had a v1 preference.
    func initialize(_ snapshot: ProtectionSnapshot) throws {
        let marker = ".initialized-v2"
        let file = openat(fd, marker, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard file >= 0 else {
            throw errno == EEXIST ? ProtectionError.corrupt : ProtectionError.unavailable
        }
        close(file)
        do {
            try commit(snapshot)
        } catch {
            if (try? exists()) == false { unlinkat(fd, marker, 0) }
            throw error
        }
    }

    func commit(_ snapshot: ProtectionSnapshot) throws {
        try validate()
        guard let data = try? JSONEncoder().encode(snapshot), data.count <= Self.byteLimit
        else { throw ProtectionError.unavailable }
        let temporary = UUID().uuidString
        let output = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard output >= 0 else { throw ProtectionError.unavailable }
        defer {
            close(output)
            unlinkat(fd, temporary, 0)
        }
        let handle = FileHandle(fileDescriptor: output, closeOnDealloc: false)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch { throw ProtectionError.unavailable }
        guard renameat(fd, temporary, fd, Self.file) == 0, fsync(fd) == 0, try read() == snapshot
        else { throw ProtectionError.unavailable }
    }
}
