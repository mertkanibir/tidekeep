import Accessibility
import SwiftUI
import TideCore

struct QuickOpen: View {
    let model: Workspace
    private let index: QuickOpenIndex

    @State private var hovered: QuickOpenDestination?
    @State private var query: String
    @State private var results: QuickOpenResults

    init(model: Workspace) {
        let initialQuery = model.quickQuery
        self.model = model
        index = QuickOpenIndex(report: model.report)
        _query = State(initialValue: initialQuery)
        var restored = index.results(for: initialQuery)
        restored.restore(model.quickCursor)
        _results = State(initialValue: restored)
    }

    private var browsing: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Quick Open").font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                if model.isSample { Tag(text: "Sample", symbol: "sparkles", tint: .iris) }
                Spacer()
                Button {
                    model.panel = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.muted)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close Quick Open").help("Close (Esc)")
            }
            .padding(.bottom, 18)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(
                    Color.muted
                ).accessibilityHidden(true)
                QuickOpenField(
                    text: query,
                    prompt: model.report == nil ? "Search pages" : "Search pages, projects, files or paths",
                    change: update, perform: perform
                )
                if !query.isEmpty {
                    Button {
                        update("")
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted)
                    }.buttonStyle(PressStyle()).accessibilityLabel("Clear Quick Open search")
                }
            }
            .padding(.horizontal, 16).frame(height: 46)
            .background(Color.soft.opacity(0.81), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.42), lineWidth: 0.9).allowsHitTesting(false))
            HStack {
                Text(browsing ? "Pages" : "Results").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(summary).captionStyle().monospacedDigit()
            }
            .padding(.top, 16).padding(.bottom, 8)
            Group {
                if results.rows.isEmpty { empty } else { list }
            }.frame(height: 334, alignment: .top)
            Divider().padding(.top, 12).padding(.bottom, 13)
            footer
        }
        .padding(.horizontal, 30).padding(.top, 25).padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Color.ink)
        .onChange(of: hovered ?? results.selected, initial: true) { _, target in model.previewResult(target) }
    }

    private var summary: String {
        if browsing {
            guard let report = model.report else { return "Scan a folder to search caches and files" }
            let caches = report.candidates.count
            let files = min(report.largeFiles.count, ExplorerProjection.limit)
            return
                "\(caches.formatted()) \(caches == 1 ? "cache" : "caches")  ·  \(files) \(files == 1 ? "file" : "files")"
        }
        if results.total > results.rows.count {
            return "Showing \(results.rows.count) of \(results.total.formatted()) matches"
        }
        return results.total == 1 ? "1 match" : "\(results.total.formatted()) matches"
    }

    private var list: some View {
        let height = results.rows.reduce(0) { $0 + $1.rowHeight + 2 } - 2
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    // Offsets keep canonically equivalent but byte-distinct paths separate.
                    ForEach(Array(results.rows.enumerated()), id: \.offset) { position, row in
                        QuickOpenRow(model: model, destination: row, selected: results.cursor == position)
                            .id(position)
                            .onHover { inside in
                                if inside { hovered = row } else if hovered == row { hovered = nil }
                            }
                    }
                }
            }
            .frame(height: min(334, height))  // Fits all eight pages in the smallest window.
            .onAppear { if results.cursor > 0 { proxy.scrollTo(results.cursor) } }
            .onChange(of: query) { proxy.scrollTo(0, anchor: .top) }
            .onChange(of: results.cursor) { _, next in proxy.scrollTo(next) }
        }
    }

    private var empty: some View {
        VStack(spacing: 9) {
            TileIcon(symbol: "magnifyingglass", tint: .muted, size: 44)
            Text("No matches").font(.headline)
            Text(
                model.report == nil
                    ? "Try a page name like “Map”." : "Try a project, tool or part of a path."
            )
            .captionStyle()
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Group {
                if results.rows.count > 1 {
                    key("↑")
                    key("↓")
                    Text("Navigate").padding(.trailing, 9)
                }
                key("esc")
                Text("Close")
            }
            .captionStyle().accessibilityHidden(true)
            Spacer()
            Button {
                results.selected?.open(in: model)
            } label: {
                HStack(spacing: 10) {
                    Text(results.selected?.actionTitle ?? "Open")
                    if results.selected != nil { Image(systemName: "return").accessibilityHidden(true) }
                }
            }
            .buttonStyle(PillButton()).keyboardShortcut(.defaultAction)
            .disabled(results.selected == nil)
        }
    }

    private func key(_ value: String) -> some View {
        Text(value).font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 6).frame(minWidth: 23, minHeight: 22)
            .background(Color.soft, in: RoundedRectangle(cornerRadius: 5))
    }

    private func update(_ value: String) {
        hovered = nil
        query = value
        model.quickQuery = value
        model.quickCursor = 0
        results = index.results(for: value)
    }

    private func perform(_ command: QuickOpenField.Command) {
        switch command {
        case .up, .down:
            hovered = nil
            results.move(down: command == .down)
            model.quickCursor = results.cursor
            if let selected = results.selected {
                AccessibilityNotification.Announcement(
                    "\(selected.label(in: model)), \(results.cursor + 1) of \(results.rows.count)"
                ).post()
            }
        case .submit: results.selected?.open(in: model)
        case .cancel: model.panel = nil
        }
    }
}

private struct QuickOpenRow: View {
    let model: Workspace
    let destination: QuickOpenDestination
    let selected: Bool

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let label = destination.label(in: model)
        Button {
            destination.open(in: model)
        } label: {
            HStack(spacing: 11) {
                switch destination {
                case .page(let page):
                    TileIcon(symbol: page.symbol, size: 28)
                    Text(page.rawValue)
                    Spacer()
                    if page == model.page { Text("Current").captionStyle() }
                    if let key = destination.pageKey {
                        Text(verbatim: "⌘\(key)").monospacedDigit().foregroundStyle(Color.muted)
                    }
                case .cache(let cache):
                    let tool = ToolKind(cache.kind)
                    TileIcon(symbol: tool.symbol, tint: tool.color, size: 34)
                    entry(title: cache.project, type: tool.title, path: cache.path, bytes: cache.bytes)
                case .file(let file):
                    let kind = ExplorerKind.classify(file.path)
                    TileIcon(symbol: kind.symbol, tint: kind.tint, size: 34)
                    entry(
                        title: ExplorerPath.name(file.path), type: "Files", path: file.path,
                        bytes: file.bytes)
                }
            }
            .font(.system(size: 13.5, weight: .medium))
            .padding(.horizontal, 10).frame(height: destination.rowHeight)
            .contentShape(Rectangle())
            .background(
                selected ? Color.ocean.opacity(0.095) : hovered ? Color.soft.opacity(0.40) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.ocean.opacity(0.46) : .clear)
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(destination.pageKey.map { KeyboardShortcut(KeyEquivalent($0)) })
        .onHover { hovered = $0 }
        .animation(reduce ? nil : .easeOut(duration: 0.12), value: selected)
        .help(label)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityHint(Text(destination.actionTitle))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func entry(title: String, type: String, path: String, bytes: UInt64) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: title).fontWeight(.semibold)
                    Text(type).captionStyle().fixedSize()
                }
                Text(verbatim: path).font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.muted)
            }
            .lineLimit(1).truncationMode(.middle).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.protected.contains(path) { Image(systemName: "pin.fill").foregroundStyle(Color.iris) }
            Text(Format.size(bytes)).monospacedDigit().fixedSize()
        }
    }
}

extension QuickOpenDestination {
    var pageKey: Character? {
        guard case .page(let page) = self, let index = Page.allCases.firstIndex(of: page), index < 9
        else { return nil }
        return Character(String(index + 1))
    }
    fileprivate var rowHeight: CGFloat {
        if case .page = self { return 40 }
        return 54
    }

    fileprivate var actionTitle: String {
        switch self {
        case .page: "Open page"
        case .cache: "View details"
        case .file: "Show in Files"
        }
    }

    @MainActor fileprivate func label(in model: Workspace) -> String {
        switch self {
        case .page(let page): return page == model.page ? "\(page.rawValue), current page" : page.rawValue
        case .cache(let cache):
            let pinned = model.protected.contains(cache.path) ? ", protected" : ""
            return
                "\(cache.project), \(ToolKind(cache.kind).title), \(cache.path), \(Format.size(cache.bytes))\(pinned)"
        case .file(let file): return "\(file.path), \(Format.size(file.bytes))"
        }
    }
}
