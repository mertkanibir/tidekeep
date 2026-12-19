import Darwin
import Foundation

public enum MapInspectionError: LocalizedError, Sendable {
    case changed, incomplete, localOnly

    public var errorDescription: String? {
        switch self {
        case .changed: "This folder changed or is unavailable. Scan the selected folder again."
        case .incomplete: "Some entries could not be measured. Try again when the folder is stable."
        case .localOnly: "Tidekeep couldn’t enable local-only inspection."
        }
    }
}

/// A separate, read-only measurement. The caller retains the existing grant
/// until this method returns. Never install this result as a workspace scan.
public enum MapInspection {
    public static func scan(
        root: URL, report: ScanReport, relative: String, breadcrumbs: [Item]
    ) async throws -> ScanReport {
        try Task.checkCancellation()
        let location = try Location(root: root, report: report, relative: relative, breadcrumbs: breadcrumbs)
        try location.verify()
        let measured = try await Scanner.scan(location.url, expected: breadcrumbs.last)
        try Task.checkCancellation()
        guard measured.root.utf8.elementsEqual(location.url.path.utf8),
              measured.rootDevice == report.rootDevice,
              measured.rootInode == breadcrumbs.last?.inode
        else { throw MapInspectionError.changed }
        try location.verify()
        guard measured.complete else { throw MapInspectionError.incomplete }
        return ScanReport(
            status: measured.status, message: measured.message, root: measured.root,
            rootDevice: measured.rootDevice, rootInode: measured.rootInode,
            files: measured.files, folders: measured.folders, bytes: measured.bytes,
            logical: measured.logical, skipped: measured.skipped, complete: measured.complete,
            warnings: measured.warnings, items: measured.items, largeFiles: [], candidates: []
        )
    }

    private struct Location {
        let root: String
        let device: UInt64
        let inode: UInt64
        let url: URL
        let names: [String]
        let breadcrumbs: [Item]

        init(root: URL, report: ScanReport, relative: String, breadcrumbs: [Item]) throws {
            guard !relative.isEmpty, relative.utf8.count < 1024, !breadcrumbs.isEmpty, breadcrumbs.count <= 80,
                  report.root.utf8.count < 1024 else { throw MapInspectionError.changed }
            let full = report.root + "/" + relative
            let url = URL(filePath: full, directoryHint: .isDirectory)
            let names = relative.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
                .map { String(decoding: $0, as: UTF8.self) }
            guard root.isFileURL, root.host == nil || root.host == "" || root.host == "localhost",
                  report.status == "ok", report.rootInode != 0, report.root.hasPrefix("/"),
                  report.root.utf8.elementsEqual(root.path.utf8), full.utf8.count < 1024,
                  full.utf8.elementsEqual(url.path.utf8), !full.contains("\0"),
                  names.count == breadcrumbs.count
            else { throw MapInspectionError.changed }
            var prefix = ""
            var inventory = report.items
            for (index, name) in names.enumerated() {
                let entry = breadcrumbs[index]
                prefix += (index == 0 ? "" : "/") + name
                guard !name.isEmpty, name != ".", name != "..", !name.utf8.contains(UInt8(ascii: "\\")),
                      !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
                      entry.path.utf8.elementsEqual(prefix.utf8), entry.directory,
                      entry.device == report.rootDevice, (entry.inode ?? 0) != 0
                else { throw MapInspectionError.changed }
                // Anchor the first two names to the original inventory. Further
                // entries come from the checked subfolder scans in MapTrail.
                if index < 2 {
                    guard let original = inventory.first(where: { $0.path.utf8.elementsEqual(prefix.utf8) }),
                          original.directory, original.device == entry.device, original.inode == entry.inode,
                          original.modified == entry.modified, original.modifiedNs == entry.modifiedNs,
                          original.changed == entry.changed, original.changedNs == entry.changedNs
                    else { throw MapInspectionError.changed }
                    inventory = original.children
                }
            }
            self.root = report.root
            self.device = report.rootDevice
            self.inode = report.rootInode
            self.url = url
            self.names = names
            self.breadcrumbs = breadcrumbs
        }

        func verify() throws {
            do {
                try ExecutionAccess.withLocalReads {
                    let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NONBLOCK
                    var fd = open(root, flags | O_NOFOLLOW_ANY)
                    guard fd >= 0 else { throw MapInspectionError.changed }
                    defer { close(fd) }
                    var info = stat()
                    var fs = statfs()
                    guard fstat(fd, &info) == 0, local(info), info.st_ino == inode,
                          fstatfs(fd, &fs) == 0, fs.f_flags & UInt32(MNT_LOCAL) != 0
                    else { throw MapInspectionError.changed }
                    for (name, entry) in zip(names, breadcrumbs) {
                        try Task.checkCancellation()
                        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, matches(info, entry)
                        else { throw MapInspectionError.changed }
                        let next = openat(fd, name, flags | O_NOFOLLOW)
                        guard next >= 0 else { throw MapInspectionError.changed }
                        close(fd)
                        fd = next
                        guard fstat(fd, &info) == 0, matches(info, entry)
                        else { throw MapInspectionError.changed }
                    }
                }
            } catch CleanupError.unavailable {
                throw MapInspectionError.localOnly
            }
        }

        private func local(_ info: stat) -> Bool {
            info.st_mode & S_IFMT == S_IFDIR && info.st_flags & UInt32(SF_DATALESS) == 0
                && UInt64(UInt32(bitPattern: info.st_dev)) == device
        }

        private func matches(_ info: stat, _ entry: Item) -> Bool {
            local(info) && info.st_ino == entry.inode
                && Int64(info.st_mtimespec.tv_sec) == entry.modified
                && Int64(info.st_mtimespec.tv_nsec) == entry.modifiedNs
                && Int64(info.st_ctimespec.tv_sec) == entry.changed
                && Int64(info.st_ctimespec.tv_nsec) == entry.changedNs
        }
    }
}
