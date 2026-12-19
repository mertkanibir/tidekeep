import Foundation

/// Only the levels between the current folder and the selection are retained.
/// A level can reuse the scanner's first 40 children, or own a fresh view of
/// the largest 200 entries. Neither case replaces the original inventory.
public struct MapTrail: Sendable {
    public struct Level: Sendable {
        public let folder: Item
        public let title: String
        public let items: [Item]
        public let bytes: UInt64
        public let skipped: UInt64?
        fileprivate let base: String
    }

    public private(set) var levels: [Level] = []
    public var current: Level? { levels.last }
    public var path: String { current?.folder.path ?? "" }

    public init() {}

    /// The engine returns paths relative to the most recent scan. Convert
    /// to the original selection's coordinates without rebuilding the tree.
    public func relativePath(_ item: Item) -> String {
        guard let base = current?.base, !base.isEmpty else { return item.path }
        return base + "/" + item.path
    }

    public func title(_ item: Item) -> String {
        levels.isEmpty ? item.path : ExplorerPath.name(item.path)
    }

    public func breadcrumbs(including item: Item) -> [Item] {
        levels.map(\.folder) + [identity(item)]
    }

    public mutating func enter(_ item: Item, measured: ScanReport? = nil) {
        guard item.directory, measured != nil || !item.children.isEmpty else { return }
        let folder = identity(item)
        let level = Level(
            folder: folder, title: title(item),
            items: measured?.items ?? item.children,
            bytes: measured?.bytes ?? item.bytes,
            skipped: measured?.skipped,
            base: measured == nil ? (current?.base ?? "") : folder.path
        )
        levels.append(level)
    }

    /// Always remove one level, independent of when the triggering control was created.
    public mutating func returnToParent() {
        _ = levels.popLast()
    }

    public mutating func returnTo(_ depth: Int) {
        guard (0..<levels.count).contains(depth) else { return }
        levels.removeLast(levels.count - depth)
    }

    private func identity(_ item: Item) -> Item {
        Item(
            path: relativePath(item), bytes: item.bytes, logical: item.logical,
            files: item.files, directory: item.directory, device: item.device, inode: item.inode,
            modified: item.modified, modifiedNs: item.modifiedNs,
            changed: item.changed, changedNs: item.changedNs)
    }
}
