import Foundation

/// Display helpers operate exclusively on scan strings, including synthetic names.
/// Never use display paths to open a file or to construct a comparison input.
public enum ExplorerPath {
    public static func name(_ path: String) -> String {
        guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return path }
        return String(decoding: path.utf8[path.utf8.index(after: slash)...], as: UTF8.self)
    }

    public static func parent(_ path: String) -> String {
        guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return "" }
        return String(decoding: path.utf8[..<slash], as: UTF8.self)
    }

    public static func full(root: String, path: String) -> String {
        guard !root.isEmpty else { return path }
        return root + (root.hasSuffix("/") ? "" : "/") + path
    }
}

/// Extension hints only. Classifying a name must never require opening it.
public enum ExplorerKind: String, CaseIterable, Identifiable, Sendable {
    case video = "Video"
    case image = "Images"
    case audio = "Audio"
    case archive = "Archives"
    case document = "Documents"
    case diskImage = "Disk images"
    case developer = "Developer"
    case other = "Other"

    public var id: Self { self }

    public static func classify(_ path: String) -> Self {
        let leaf = ExplorerPath.name(path)
        guard let dot = leaf.lastIndex(of: "."), dot != leaf.startIndex else { return .other }
        switch leaf[leaf.index(after: dot)...].lowercased() {
        case "mp4", "mov", "m4v", "mkv", "avi", "webm", "mpeg", "mpg", "mxf", "mts", "m2ts", "wmv":
            return .video
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "exr", "svg", "webp", "avif", "tif", "tiff",
            "bmp", "raw", "dng", "psd", "cr2", "cr3", "nef", "arw":
            return .image
        case "wav", "m4a", "mp3", "aif", "aiff", "flac", "aac", "ogg", "opus", "caf", "alac":
            return .audio
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst", "lz4", "pkg", "xip":
            return .archive
        case "pdf", "pages", "key", "numbers", "txt", "rtf", "csv", "md", "doc", "docx", "ppt",
            "pptx", "xls", "xlsx", "epub":
            return .document
        case "dmg", "iso", "img", "vmdk", "vdi", "qcow2", "sparseimage", "vhd", "vhdx":
            return .diskImage
        case "swift", "m", "mm", "c", "cpp", "h", "rs", "js", "ts", "py", "java", "jar", "o", "a",
            "dylib", "so", "rlib", "rmeta", "pcm", "swiftmodule", "wasm", "ipa", "apk", "xcarchive":
            return .developer
        default: return .other
        }
    }
}

public enum ExplorerMetric: String, CaseIterable, Identifiable, Sendable {
    case allocated = "Allocated"
    case logical = "Logical"
    public var id: Self { self }

    public func size(of item: Item) -> UInt64 {
        self == .allocated ? item.bytes : item.logical
    }
}

public enum ExplorerOrder: String, CaseIterable, Identifiable, Sendable {
    case largest = "Largest first"
    case smallest = "Smallest first"
    case name = "Name"
    case newest = "Newest first"
    public var id: Self { self }
}

public struct ExplorerQuery: Equatable, Sendable {
    public var text: String
    public var kind: ExplorerKind?
    public var metric: ExplorerMetric
    public var minimum: UInt64
    /// Empty for the whole list. Otherwise a scan-relative directory with no trailing slash.
    public var folder: String
    public var order: ExplorerOrder
    public var matchesOnly: Bool

    public init(
        text: String = "", kind: ExplorerKind? = nil, metric: ExplorerMetric = .allocated,
        minimum: UInt64 = 0, folder: String = "", order: ExplorerOrder = .largest,
        matchesOnly: Bool = false
    ) {
        self.text = text
        self.kind = kind
        self.metric = metric
        self.minimum = minimum
        self.folder = folder
        self.order = order
        self.matchesOnly = matchesOnly
    }

    fileprivate func precedes(_ a: Item, _ b: Item) -> Bool {
        switch order {
        case .largest, .smallest:
            let left = metric.size(of: a)
            let right = metric.size(of: b)
            if left != right { return order == .largest ? left > right : left < right }
        case .name:
            let result = ExplorerPath.name(a.path).localizedStandardCompare(ExplorerPath.name(b.path))
            if result != .orderedSame { return result == .orderedAscending }
        case .newest:
            switch (a.modified, b.modified) {
            case (let left?, let right?):
                if left != right { return left > right }
                let lns = a.modifiedNs ?? 0
                let rns = b.modifiedNs ?? 0
                if lns != rns { return lns > rns }
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): break
            }
        }
        return a.path.utf8.lexicographicallyPrecedes(b.path.utf8)
    }
}

public struct ExplorerTotals: Equatable, Sendable {
    public private(set) var count = 0
    public private(set) var allocated: UInt64 = 0
    public private(set) var logical: UInt64 = 0

    public subscript(_ metric: ExplorerMetric) -> UInt64 {
        metric == .allocated ? allocated : logical
    }

    fileprivate mutating func add(_ item: Item) {
        count += 1
        allocated += min(item.bytes, .max - allocated)
        logical += min(item.logical, .max - logical)
    }
}

public struct ExplorerSlice: Identifiable, Equatable, Sendable {
    public var id: ExplorerKind { kind }
    public let kind: ExplorerKind
    public let totals: ExplorerTotals
}

public enum ExplorerGroupOrder: String, CaseIterable, Sendable {
    case size = "Largest first"
    case members = "Most files"
}

extension ComparisonReport {
    /// Match any member, but always return the entire group for review.
    public func matchingGroups(query: String, root: String, order: ExplorerGroupOrder) -> [ContentGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = groups.filter { group in
            term.isEmpty
                || group.items.contains {
                    ExplorerPath.full(root: root, path: $0.path).localizedStandardContains(term)
                }
        }
        return matches.sorted { lhs, rhs in
            if order == .members, lhs.items.count != rhs.items.count {
                return lhs.items.count > rhs.items.count
            }
            if lhs.logicalBytes != rhs.logicalBytes { return lhs.logicalBytes > rhs.logicalBytes }
            return lhs.id.utf8.lexicographicallyPrecedes(rhs.id.utf8)
        }
    }

    /// A link back to a confirmed group requires the complete original record.
    /// A similar name, a shared length or a changed identity is insufficient.
    public func group(containing file: Item) -> ContentGroup? {
        groups.first { group in
            group.items.contains { $0 == file && $0.path.utf8.elementsEqual(file.path.utf8) }
        }
    }
}

/// The chart always represents the original capped list. Filters act on rows and
/// their subtotal only. Comparison uses the unmodified ScanReport independently.
public struct ExplorerProjection: Sendable {
    public static let limit = 100

    /// Size peers from metadata only. Eligibility and byte checks stay in ContentComparison.
    public static func lengthPeerCount(_ files: [Item]) -> Int {
        let sizes = Dictionary(grouping: files.prefix(limit).filter { $0.logical > 0 }, by: \.logical)
        return sizes.values.reduce(0) { $0 + ($1.count > 1 ? $1.count : 0) }
    }

    public let totals: ExplorerTotals
    public let slices: [ExplorerSlice]
    public let items: [Item]
    public let visible: ExplorerTotals

    public init(
        _ files: [Item], query: ExplorerQuery = .init(), comparison: ComparisonReport? = nil,
        root: String = ""
    ) {
        let search = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = (query.folder + "/").utf8
        var kinds = [ExplorerKind: ExplorerTotals]()
        var all = ExplorerTotals()
        var filtered = ExplorerTotals()
        var rows = [Item]()
        for file in files.prefix(Self.limit) {
            let kind = ExplorerKind.classify(file.path)
            all.add(file)
            kinds[kind, default: ExplorerTotals()].add(file)
            guard query.kind == nil || kind == query.kind,
                query.metric.size(of: file) >= query.minimum,
                query.folder.isEmpty || file.path.utf8.starts(with: prefix),
                search.isEmpty
                    || ExplorerPath.full(root: root, path: file.path).localizedStandardContains(search),
                !query.matchesOnly || comparison?.group(containing: file) != nil
            else { continue }
            rows.append(file)
            filtered.add(file)
        }
        totals = all
        visible = filtered
        items = rows.sorted(by: query.precedes)
        slices = kinds.map { ExplorerSlice(kind: $0.key, totals: $0.value) }.sorted {
            let a = $0.totals[query.metric]
            let b = $1.totals[query.metric]
            return a == b ? $0.kind.rawValue < $1.kind.rawValue : a > b
        }
    }
}
