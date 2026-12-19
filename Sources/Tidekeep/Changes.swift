import SwiftUI
import TideCore

struct Changes: View {
    let earlier: ScanReport
    let later: ScanReport

    var body: some View {
        if let comparison = FolderChanges(earlier: earlier, later: later) {
            ChangesCard(comparison: comparison)
        } else {
            Note(
                symbol: "exclamationmark.triangle",
                text: "Comparison unavailable. Tidekeep needs two complete scans of the same folder.",
                tint: .amber)
        }
    }
}

private struct ChangesCard: View {
    let comparison: FolderChanges
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var caches: Bool
    @State private var expanded = false
    @State private var query = ""
    private let previewCount = 4

    init(comparison: FolderChanges) {
        self.comparison = comparison
        _caches = State(initialValue: comparison.folders.isEmpty && !comparison.caches.isEmpty)
    }

    var body: some View {
        let rows = caches ? comparison.caches : comparison.folders
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Since the last scan") {
                if !comparison.folders.isEmpty || !comparison.caches.isEmpty {
                    Picker("Changes by", selection: $caches) {
                        Text("Folders (\(comparison.folders.count))").tag(false)
                        Text("Caches (\(comparison.caches.count))").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented)
                    .onChange(of: caches) {
                        query = ""
                        expanded = false
                    }
                }
            }
            total
            if comparison.skippedBefore > 0 || comparison.skippedAfter > 0 {
                let counts =
                    "\(comparison.skippedBefore.formatted()) before, \(comparison.skippedAfter.formatted()) now"
                Note(
                    symbol: "minus.circle", text: "Skipped paths · \(counts). Sizes cover measured files only.",
                    tint: .amber)
            }
            if rows.isEmpty {
                Text(emptyMessage).captionStyle()
            } else {
                list(rows)
                Note(text: scopeNote)
            }
        }
        .padding(22).surface()
        .animation(reduce ? nil : .smooth(duration: 0.25), value: caches)
        .animation(reduce ? nil : .snappy(duration: 0.22), value: expanded)
    }

    private var emptyMessage: String {
        if caches { return "No changes in recognized caches." }
        if comparison.netAllocation != 0 {
            return
                "Listed folder totals stayed the same. The overall change includes files and folders outside this list."
        }
        return comparison.caches.isEmpty
            ? "No changes in listed folder totals or recognized caches."
            : "Listed top-level folder totals stayed the same."
    }

    private var scopeNote: String {
        if caches {
            return
                "Cache sizes count toward the folder total. A cache can leave this list if its build layout changes."
        }
        return
            "Folders come from the 200 largest top-level items. A folder can leave this list without being deleted."
    }

    private var total: some View {
        let summary = sizes(comparison.before, comparison.after, comparison.netAllocation)
        return HStack(spacing: 10) {
            changeTag(comparison.netAllocation, whenEqual: "No net change")
            Text("Whole folder").fontWeight(.medium)
            Text(Format.size(comparison.before))
            Image(systemName: "arrow.right").font(.caption)
            Text("\(Format.size(comparison.after)) allocated")
        }
        .captionStyle().monospacedDigit()
        .help(summary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Whole folder allocation")
        .accessibilityValue(summary)
    }

    @ViewBuilder private func list(_ rows: [FolderChanges.Row]) -> some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = search.isEmpty ? rows : rows.filter { $0.path.localizedCaseInsensitiveContains(search) }
        let shown = matches.prefix(expanded ? matches.count : previewCount)
        let maximum = shown.map(\.largestSize).max() ?? 0

        if expanded {
            HStack {
                FilterField(text: $query, placeholder: "Filter changed paths")
                Spacer()
                Button("Show less") {
                    expanded = false
                    query = ""
                }.actionStyle()
            }
        }
        if shown.isEmpty {
            Text("No changed paths match this search.").captionStyle()
        } else {
            VStack(spacing: 4) {
                HStack(spacing: 12) {
                    Text(caches ? "Developer cache" : "Top-level folder")
                    Spacer()
                    column("Before", tint: .muted)
                    column("Now", tint: .ocean)
                    Text("Change").frame(width: 125, alignment: .trailing)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.muted)
                .accessibilityHidden(true)
                Divider().padding(.vertical, 4)
                LazyVStack(spacing: 10) {
                    ForEach(shown) { row in
                        ChangeLine(row: row, maximum: maximum)
                    }
                }.id(caches)
            }
            if !expanded && rows.count > previewCount {
                Button {
                    expanded = true
                } label: {
                    Label("Show all \(rows.count) changes", systemImage: "chevron.down")
                }.actionStyle()
            }
        }
    }

    private func column(_ label: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(tint).frame(width: 12, height: 4)
            Text(label)
        }.frame(width: 78, alignment: .trailing)
    }
}

private struct ChangeLine: View {
    let row: FolderChanges.Row
    let maximum: UInt64
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var arrived = false

    private var annotation: (title: String, explanation: String) {
        switch row.detail {
        case .fileCount(let old, let new):
            return ("File count", "File count changed from \(old.formatted()) to \(new.formatted()).")
        case .logicalSize(let old, let new):
            return ("Logical size", "Logical size changed from \(bytes(old)) to \(bytes(new)).")
        case .reviewEligibility(let nowEligible):
            let status = nowEligible ? "now meets" : "no longer meets"
            return ("Review status", "The cache \(status) the scanner’s review criteria.")
        case .metadata:
            return ("Details changed", "Cache metadata changed.")
        case nil:
            if row.before == nil { return ("Newly visible", "Newly visible.") }
            if row.after == nil { return ("No longer listed", "No longer listed.") }
            return ("", "")
        }
    }

    var body: some View {
        let tool = row.cacheKind.map(ToolKind.init)
        let note = annotation
        let detail = [tool?.title, note.explanation, sizes(row.before, row.after, row.delta)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        HStack(spacing: 12) {
            TileIcon(symbol: tool?.symbol ?? "folder.fill", tint: tool?.color ?? .ocean, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                if let project = row.project {
                    Text(project).fontWeight(.semibold)
                    Text(row.path).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.muted)
                } else {
                    Text(row.path).fontWeight(.medium)
                }
            }
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 4) {
                bar(row.before, tint: .muted)
                bar(row.after, tint: .ocean)
            }
            .frame(minWidth: 85, maxWidth: 180)
            .onAppear {
                withAnimation(reduce ? nil : .smooth(duration: 0.55)) { arrived = true }
            }
            amount(row.before).foregroundStyle(Color.muted)
            amount(row.after).fontWeight(.medium)
            Group {
                if let delta = row.delta {
                    changeTag(delta, whenEqual: note.title)
                } else {
                    Tag(text: note.title, tint: row.before == nil ? .iris : .muted)
                }
            }.frame(width: 125, alignment: .trailing)
        }
        .monospacedDigit()
        .help("\(row.path)\n\(detail)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.path)
        .accessibilityValue(detail)
    }

    private func amount(_ value: UInt64?) -> some View {
        Text(value.map { Format.size($0) } ?? "—")
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: 78, alignment: .trailing)
    }

    private func bar(_ bytes: UInt64?, tint: Color) -> some View {
        GeometryReader { proxy in
            if let bytes {
                let fraction = CGFloat(bytes) / CGFloat(max(1, maximum))
                Capsule().fill(Color.soft)
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint.gradient)
                            .frame(width: proxy.size.width * (arrived || reduce ? fraction : 0))
                    }
            }
        }.frame(height: 5)
    }
}

private func changeTag(_ delta: Int128, whenEqual: String) -> some View {
    let value = Format.size(UInt64(delta.magnitude))
    return Tag(
        text: delta == 0 ? whenEqual : "\(delta > 0 ? "+" : "−")\(value)",
        symbol: delta == 0 ? nil : delta > 0 ? "arrow.up.right" : "arrow.down.right",
        tint: delta == 0 ? .muted : delta > 0 ? .ocean : .lagoon)
}

private func bytes(_ count: UInt64) -> String {
    count == 1 ? "1 byte" : "\(count.formatted()) bytes"
}

private func sizes(_ before: UInt64?, _ after: UInt64?, _ delta: Int128?) -> String {
    let snapshots = "Before \(before.map(bytes) ?? "unlisted"). Now \(after.map(bytes) ?? "unlisted")."
    guard let delta, delta != 0 else { return snapshots }
    let direction = delta > 0 ? "Increased" : "Decreased"
    return "\(snapshots) \(direction) by \(bytes(UInt64(delta.magnitude)))."
}
