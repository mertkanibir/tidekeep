import SwiftUI
import TideCore

private enum ExplorerTab: String, CaseIterable {
    case files = "Browse"
    case duplicates = "Duplicates"
}

struct LargeFilesScreen: View {
    @Bindable var model: Workspace
    @State private var tab = ExplorerTab.files
    @State private var kind: ExplorerKind?
    @State private var metric = ExplorerMetric.allocated
    @State private var minimum: UInt64 = 0
    @State private var folder = ""
    @State private var order = ExplorerOrder.largest
    @State private var expanded: [UInt8]?
    @State private var matchesOnly = false
    @State private var focusedGroup: String?
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var hasMatches: Bool { model.comparison?.groups.isEmpty == false }

    private var text: Binding<String> {
        Binding(get: { model.search(on: .large) }, set: { model.search($0, on: .large) })
    }
    private var query: ExplorerQuery {
        ExplorerQuery(
            text: model.search(on: .large), kind: kind, metric: metric,
            minimum: minimum, folder: folder, order: order, matchesOnly: matchesOnly && hasMatches)
    }

    private var filtering: Bool {
        !model.search(on: .large).isEmpty || kind != nil || minimum > 0 || !folder.isEmpty || query.matchesOnly
    }

    var body: some View {
        if let report = model.report, !report.largeFiles.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                navigation(report)
                if !report.complete {
                    Note(
                        symbol: "exclamationmark.triangle", text: "Partial scan. Some files may be missing.",
                        tint: .amber)
                }
                switch tab {
                case .files:
                    let projection = ExplorerProjection(
                        report.largeFiles, query: query,
                        comparison: model.comparison, root: model.origin)
                    ExplorerBreakdown(
                        totals: projection.totals, slices: projection.slices,
                        metric: $metric, selection: $kind
                    )
                    .onChange(of: projection.visible, initial: true) { _, current in
                        model.focus.fileScope = .init(
                            bytes: current[metric], label: filtering ? "Filtered files" : "Largest files",
                            maximum: metric == .logical ? report.logical : report.bytes)
                    }
                    .onChange(of: metric) { _, kind in
                        model.focus.fileScope = .init(
                            bytes: projection.visible[kind], label: kind.rawValue,
                            maximum: kind == .logical ? report.logical : report.bytes)
                    }
                    controls(report)
                    fileList(projection)
                    Note(
                        text:
                            "Types come from filename extensions. The scan keeps up to 100 files ranked by allocated size. Hard links count once and APFS copies can share storage."
                    )
                case .duplicates:
                    ExplorerComparison(model: model, focusedGroup: $focusedGroup)
                }
            }
            .onChange(of: tab) {
                if tab == .files { focusedGroup = nil } else { model.focus.fileScope = nil }
                model.focus.clearPreview()
            }
            .onChange(of: hasMatches) {
                matchesOnly = false
                focusedGroup = nil
            }
        } else if let report = model.report {
            EmptyPanel(
                model: model, symbol: "doc.text.magnifyingglass", title: "No large files listed",
                description: report.complete
                    ? "The scan found no files to show here. Choose another folder to explore."
                    : "The scan was incomplete. Check scan coverage or try a smaller folder.")
        } else {
            EmptyPanel(
                model: model, symbol: "doc.text.magnifyingglass", title: "Find the largest files",
                description:
                    "Explore up to 100 files by size or type. You can compare their contents separately. Large files are never selected for cleanup."
            )
        }
    }

    private func navigation(_ report: ScanReport) -> some View {
        HStack(spacing: 14) {
            TideSwitch("File view", choices: ExplorerTab.allCases, value: $tab) { $0.rawValue }
            Spacer(minLength: 0)
            if model.isSample {
                Tag(text: "Synthetic files", symbol: "sparkles", tint: .iris)
            } else {
                let count = min(report.largeFiles.count, ExplorerProjection.limit)
                Text(count == 1 ? "1 file by allocated size" : "Top \(count) by allocated size")
                    .captionStyle()
                Tag(text: "Read only", symbol: "lock.fill", tint: .lagoon)
            }
        }
    }

    private func controls(_ report: ScanReport) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                FilterField(text: text, placeholder: "Search names or paths")
                Spacer(minLength: 0)
                if hasMatches {
                    Toggle("Matches only", isOn: $matchesOnly)
                        .toggleStyle(.button)
                        .help("Only show files in a byte-confirmed group")
                }
                TideMenu(
                    label: "Minimum size",
                    choices: [0, 10, 100, 500, 1000, 5000].map { UInt64($0) * 1_000_000 }, value: $minimum,
                    title: { $0 == 0 ? "Any size" : Format.size($0) + "+" })
                TideMenu(
                    label: "Sort files", choices: ExplorerOrder.allCases, value: $order, title: { $0.rawValue },
                    enabled: {
                        $0 != .newest
                            || report.largeFiles.prefix(ExplorerProjection.limit).contains {
                                $0.modified != nil
                            }
                    })
            }
            if !folder.isEmpty {
                let full = ExplorerPath.full(root: model.origin, path: folder)
                HStack(spacing: 10) {
                    Button {
                        folder = ExplorerPath.parent(folder)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title3)
                    }
                    .actionStyle().help("Go up one folder").accessibilityLabel("Go up one folder")
                    Text(verbatim: full).lineLimit(1).truncationMode(.middle)
                        .font(.system(size: 12, design: .monospaced)).help(full)
                    Spacer(minLength: 0)
                    Button("All folders") { folder = "" }.actionStyle()
                }
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(Color.soft, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func fileList(_ projection: ExplorerProjection) -> some View {
        VStack(spacing: 0) {
            listHeader(projection)
            Divider()
            if projection.items.isEmpty {
                VStack(spacing: 8) {
                    TileIcon(symbol: "line.3.horizontal.decrease.circle", tint: .muted)
                    Text("No files match these filters").font(.headline)
                    Text("Try another name, file type or minimum size.").captionStyle()
                }
                .padding(28).frame(maxWidth: .infinity)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(projection.items, id: \.explorerID) { item in
                        ExplorerFileRow(
                            model: model, item: item, metric: metric, total: projection.totals[metric],
                            expanded: expanded == item.explorerID,
                            toggle: {
                                withAnimation(reduce ? nil : .snappy(duration: 0.24)) {
                                    expanded = expanded == item.explorerID ? nil : item.explorerID
                                }
                            },
                            folder: $folder, selectedKind: $kind,
                            group: model.comparison?.group(containing: item),
                            showGroup: { id in
                                focusedGroup = id
                                tab = .duplicates
                            }
                        )
                        if item.explorerID != projection.items.last?.explorerID {
                            Divider().padding(.leading, 18)
                        }
                    }
                }
            }
        }
        .onChange(of: query) { expanded = nil }
    }

    private func listHeader(_ projection: ExplorerProjection) -> some View {
        HStack(spacing: 12) {
            Text(
                "\(projection.visible.count) of \(projection.totals.count) \(projection.totals.count == 1 ? "file" : "files")"
            )
            .accessibilityAddTraits(.isHeader)
            if let kind {
                Button {
                    self.kind = nil
                } label: {
                    Tag(text: kind.rawValue, symbol: "xmark.circle.fill", tint: kind.tint)
                }.buttonStyle(PressStyle()).accessibilityLabel("Clear \(kind.rawValue) filter")
            }
            if filtering {
                Button("Clear filters") {
                    model.search("", on: .large)
                    minimum = 0
                    matchesOnly = false
                    kind = nil
                    folder = ""
                }.actionStyle()
            }
            Spacer(minLength: 0)
            Text("\(Format.size(projection.visible.allocated)) allocated")
                .foregroundStyle(metric == .allocated ? Color.ink : Color.muted)
            Text("\(Format.size(projection.visible.logical)) logical")
                .foregroundStyle(metric == .logical ? Color.ink : Color.muted)
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Color.muted)
        .padding(.horizontal, 18).frame(minHeight: 44)
    }
}

extension Item {
    // Swift strings compare canonically equivalent names as equal. Preserve
    // distinct spellings in both SwiftUI identity and the expanded row state.
    fileprivate var explorerID: [UInt8] { Array(path.utf8) }
}
