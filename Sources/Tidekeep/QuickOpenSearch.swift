import Foundation
import TideCore

enum QuickOpenDestination: Equatable {
    case page(Page)
    case cache(Candidate)
    case file(Item)

    /// A result is a destination in Tidekeep. Paths never become filesystem URLs.
    @MainActor func open(in model: Workspace) {
        guard case .quickOpen = model.panel, !model.active, !model.choosing else { return }
        switch self {
        case .page(let page):
            model.panel = nil
            model.navigate(page)
        case .cache(let cache):
            guard
                model.candidates.contains(where: { $0.path.utf8.elementsEqual(cache.path.utf8) && $0 == cache })
            else { return }
            model.panel = .details(cache)
        case .file(let file):
            guard
                model.report?.largeFiles.prefix(ExplorerProjection.limit).contains(where: {
                    $0.path.utf8.elementsEqual(file.path.utf8) && $0 == file
                }) == true
            else { return }
            model.panel = nil
            model.openResult(file)
        }
    }
}

struct QuickOpenResults {
    let rows: [QuickOpenDestination]
    let total: Int
    private(set) var cursor = 0

    var selected: QuickOpenDestination? { rows.isEmpty ? nil : rows[cursor] }

    mutating func restore(_ index: Int) {
        cursor = rows.indices.contains(index) ? index : 0
    }
    mutating func move(down: Bool) {
        guard !rows.isEmpty else { return }
        cursor = (cursor + (down ? 1 : rows.count - 1)) % rows.count
    }
}

/// Fold the searchable text once per sheet, keeping the original records for display and navigation.
struct QuickOpenIndex {
    static let limit = 40

    private enum Match: Int, CaseIterable { case exact, prefix, substring, detail }

    private struct Entry {
        let destination: QuickOpenDestination
        let title: String
        let path: String
        let keywords: String

        init(_ destination: QuickOpenDestination, title: String, path: String = "", keywords: String) {
            self.destination = destination
            self.title = folded(title)
            self.path = folded(path)
            self.keywords = folded(keywords)
        }

        func rank(_ query: String, terms: [String]) -> Match? {
            if title == query || path == query { return .exact }
            if title.hasPrefix(query) { return .prefix }
            if title.contains(query) { return .substring }
            return terms.allSatisfy { title.contains($0) || keywords.contains($0) || path.contains($0) }
                ? .detail : nil
        }
    }

    private let entries: [Entry]
    private let rootPrefix: String

    init(report: ScanReport?) {
        rootPrefix = Self.folded(ExplorerPath.full(root: report?.root ?? "", path: ""))
        var entries = Page.allCases.map { Entry(.page($0), title: $0.rawValue, keywords: $0.searchTerms) }
        if let report {
            for cache in report.candidates {
                entries.append(
                    Entry(
                        .cache(cache), title: cache.project, path: cache.path,
                        keywords: ToolKind(cache.kind).title))
            }
            for file in report.largeFiles.prefix(ExplorerProjection.limit) {
                entries.append(
                    Entry(
                        .file(file), title: ExplorerPath.name(file.path), path: file.path,
                        keywords: ExplorerKind.classify(file.path).rawValue))
            }
        }
        self.entries = entries
    }

    func results(for search: String) -> QuickOpenResults {
        var query = Self.folded(search.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else {
            let pages = Page.allCases.map(QuickOpenDestination.page)
            return QuickOpenResults(rows: pages, total: pages.count)
        }
        // Accept a pasted full path without matching every row on a common parent name.
        if !rootPrefix.isEmpty, query.hasPrefix(rootPrefix), query != rootPrefix {
            query.removeFirst(rootPrefix.count)
        }
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        // Keep scan order for ties, and still find an exact name at the end of a long inventory.
        var groups = Array(repeating: [QuickOpenDestination](), count: Match.allCases.count)
        var total = 0
        for entry in entries {
            guard let rank = entry.rank(query, terms: terms)?.rawValue else { continue }
            total += 1
            if groups[rank].count < Self.limit { groups[rank].append(entry.destination) }
        }
        return QuickOpenResults(rows: Array(groups.joined().prefix(Self.limit)), total: total)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

extension Page {
    fileprivate var searchTerms: String {
        switch self {
        case .overview: "home summary"
        case .map: "storage map treemap ring folders"
        case .caches: "developer caches projects builds"
        case .large: "large files largest duplicates compare"
        case .planner: "target space planner planning"
        case .review: "selection"
        case .pins: "pins"
        case .history: "history receipts"
        }
    }
}
