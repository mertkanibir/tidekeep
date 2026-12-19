import Foundation

public struct ScanReport: Codable, Sendable, Hashable {
    public let status: String
    public let message: String
    public let root: String
    public let rootDevice: UInt64
    public let rootInode: UInt64
    public let files: UInt64
    public let folders: UInt64
    public let bytes: UInt64
    public let logical: UInt64
    public let skipped: UInt64
    public let complete: Bool
    public let warnings: [String]
    public let items: [Item]
    public let largeFiles: [Item]
    public let candidates: [Candidate]

    public init(
        status: String,
        message: String,
        root: String,
        rootDevice: UInt64,
        rootInode: UInt64,
        files: UInt64,
        folders: UInt64,
        bytes: UInt64,
        logical: UInt64,
        skipped: UInt64,
        complete: Bool,
        warnings: [String],
        items: [Item],
        largeFiles: [Item],
        candidates: [Candidate]
    ) {
        self.status = status
        self.message = message
        self.root = root
        self.rootDevice = rootDevice
        self.rootInode = rootInode
        self.files = files
        self.folders = folders
        self.bytes = bytes
        self.logical = logical
        self.skipped = skipped
        self.complete = complete
        self.warnings = warnings
        self.items = items
        self.largeFiles = largeFiles
        self.candidates = candidates
    }
}

public struct Item: Codable, Sendable, Hashable, Identifiable {
    public let path: String
    public let bytes: UInt64
    public let logical: UInt64
    public let files: UInt64
    public let directory: Bool
    public let children: [Item]
    public var id: String { path }

    public init(
        path: String,
        bytes: UInt64,
        logical: UInt64,
        files: UInt64,
        directory: Bool,
        children: [Item] = []
    ) {
        self.path = path
        self.bytes = bytes
        self.logical = logical
        self.files = files
        self.directory = directory
        self.children = children
    }
}

public struct Candidate: Codable, Sendable, Hashable, Identifiable {
    public let path: String
    public let project: String
    public let kind: String
    public let bytes: UInt64
    public let logical: UInt64
    public let files: UInt64
    public let modified: Int64
    public let eligible: Bool
    public let reason: String
    public let fingerprint: String
    public let device: UInt64
    public let inode: UInt64
    public var id: String { path }

    public init(
        path: String,
        project: String,
        kind: String,
        bytes: UInt64,
        logical: UInt64,
        files: UInt64,
        modified: Int64,
        eligible: Bool,
        reason: String,
        fingerprint: String,
        device: UInt64,
        inode: UInt64
    ) {
        self.path = path
        self.project = project
        self.kind = kind
        self.bytes = bytes
        self.logical = logical
        self.files = files
        self.modified = modified
        self.eligible = eligible
        self.reason = reason
        self.fingerprint = fingerprint
        self.device = device
        self.inode = inode
    }
}
