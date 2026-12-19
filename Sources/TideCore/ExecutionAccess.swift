import CTideEngine
import Darwin
import Foundation

/// Native checks complement the Rust inventory. A descriptor cannot make
/// Foundation's subsequent URL-based Trash call atomic.
enum ExecutionAccess {
    /// Both callers must stay synchronous while the thread is borrowed.
    /// Nested calls restore the outer policy even when an operation throws.
    static func withLocalReads<Value>(_ body: () throws -> Value) throws -> Value {
        let kind = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES
        let scope = IOPOL_SCOPE_THREAD
        let previous = getiopolicy_np(kind, scope)
        guard previous >= 0,
              setiopolicy_np(kind, scope, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0
        else { throw CleanupError.unavailable }
        defer { _ = setiopolicy_np(kind, scope, previous) }
        guard getiopolicy_np(kind, scope) == IOPOL_MATERIALIZE_DATALESS_FILES_OFF
        else { throw CleanupError.unavailable }
        return try body()
    }

    static func check(_ plan: CleanupPlan, item: Candidate) throws -> URL {
        guard CleanupPlan.supported(item),
              !plan.root.path.lowercased().hasPrefix("/users/shared/"),
              let volume = try? plan.root.resourceValues(forKeys: [
                .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsReadOnlyKey, .isUbiquitousItemKey,
              ]),
              volume.volumeIsLocal == true, volume.volumeIsInternal == true,
              volume.volumeIsReadOnly == false, volume.isUbiquitousItem != true
        else { throw CleanupError.unavailable }

        let components = item.path.split(separator: "/")
        var fd = open(plan.root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw CleanupError.invalidRoot }
        defer { close(fd) }
        var identity = try inspect(fd, device: plan.rootDevice)
        guard identity.st_ino == plan.rootInode else { throw CleanupError.invalidRoot }

        for (position, component) in components.enumerated() {
            if item.kind == "cargo", position == components.count - 3 {
                try marker(fd, "Cargo.toml", device: plan.rootDevice)
            } else if item.kind == "cargo", position == components.count - 2 {
                try marker(fd, "CACHEDIR.TAG", device: plan.rootDevice)
                try marker(fd, ".rustc_info.json", device: plan.rootDevice)
            }
            let child = openat(fd, String(component), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard child >= 0 else { throw CleanupError.unavailable }
            close(fd)
            fd = child
            identity = try inspect(fd, device: plan.rootDevice)
        }
        guard identity.st_ino == item.inode, identity.st_mtimespec.tv_sec <= item.modified else {
            throw CleanupError.changed
        }

        let path = plan.root.path + "/" + item.path
        let source = URL(filePath: path, directoryHint: .isDirectory)
        guard path.utf8.elementsEqual(source.path.utf8), matches(source, item: item) else {
            throw CleanupError.changed
        }
        if item.kind == "pythonBytecode" {
            // The adjacent .py files are outside the approved folder. Require
            // the same source identities and access at preflight as at the
            // final gate, using one descriptor-relative parser in Rust.
            try checkInventory(plan, item: item)
        }
        return source
    }

    private static func userOwned(_ info: stat, device: UInt64) -> Bool {
        UInt64(UInt32(bitPattern: info.st_dev)) == device && info.st_uid == geteuid()
            && info.st_mode & 0o022 == 0
            && info.st_flags & UInt32(
                SF_DATALESS | SF_RESTRICTED | SF_IMMUTABLE | SF_APPEND | UF_IMMUTABLE | UF_APPEND
            ) == 0
    }

    private static func inspect(_ fd: Int32, device: UInt64) throws -> stat {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              userOwned(info, device: device)
        else { throw CleanupError.unavailable }
        return info
    }

    private static func marker(_ fd: Int32, _ name: String, device: UInt64) throws {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_size > 0, info.st_nlink == 1,
              userOwned(info, device: device)
        else { throw CleanupError.unsupported }
    }

    private static func matches(_ url: URL, item: Candidate) -> Bool {
        url.withUnsafeFileSystemRepresentation { raw in
            guard let raw else { return false }
            let fd = open(raw, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            return (try? inspect(fd, device: item.device))?.st_ino == item.inode
        }
    }

    /// Repeat the candidate inventory immediately before the move. The full
    /// scan is still required to account for links outside this subtree.
    /// Python inventories also bind the matching source files in the parent.
    static func checkInventory(_ plan: CleanupPlan, item: Candidate) throws {
        guard item.fingerprint.utf8.count == 64, !item.fingerprint.contains("\0"),
              tide_validate(plan.root.path, item.path, item.fingerprint)
        else { throw CleanupError.changed }
    }

    /// No permanent-delete fallback, shell operation, helper or privilege change.
    static func moveToTrash(_ source: URL, _ item: Candidate) -> CleanupState {
        var result: NSURL?
        do {
            try FileManager.default.trashItem(at: source, resultingItemURL: &result)
        } catch {
            return matches(source, item: item) ? .failed : .uncertain
        }
        guard let result, matches(result as URL, item: item), !matches(source, item: item)
        else { return .uncertain }
        return .moved
    }
}
