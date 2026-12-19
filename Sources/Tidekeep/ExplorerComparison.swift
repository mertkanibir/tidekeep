import SwiftUI
import TideCore

/// Only explicit approval invokes Workspace.compareFiles(). Browsing, previews
/// and group review operate on existing scan records or synthetic records.
struct ExplorerComparison: View {
    let model: Workspace
    @State private var prompt = false
    @State private var requestedScan: Date?
    @Binding var focusedGroup: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.isSample {
                banner(
                    symbol: "sparkles", title: "Synthetic examples",
                    detail: "These fictional groups are separate from the sample file list. No files were read."
                )
                .padding(18).surface()
                MatchReview(model: model, result: ExplorerDemo.comparison, focusedGroup: .constant(nil))
            } else if let report = model.report {
                let count = min(report.largeFiles.count, ExplorerProjection.limit)
                let paired = ExplorerProjection.lengthPeerCount(report.largeFiles)
                if paired == 0 {
                    banner(
                        symbol: "ruler", title: "No files to compare",
                        detail: count < 2
                            ? "Comparison needs at least two large files in this scan."
                            : "No two large files share a nonzero logical size. Tidekeep checked the scan metadata and left file contents unread."
                    )
                    .padding(18).surface()
                } else {
                    approval(report, count: count)
                    if let result = model.comparison {
                        MatchReview(model: model, result: result, focusedGroup: $focusedGroup)
                    } else {
                        sizePreview(paired)
                    }
                }
            }
        }
    }

    private func approval(_ report: ScanReport, count: Int) -> some View {
        HStack(spacing: 16) {
            banner(
                symbol: "doc.on.doc.fill", title: "Find matching file contents",
                detail:
                    "Check all \(count) large files, including those hidden by filters. Only eligible local files of the same logical size are read."
            )
            Button(model.comparison == nil ? "Compare contents…" : "Compare again…") {
                requestedScan = model.scannedAt
                prompt = true
            }
            .buttonStyle(PillButton()).fixedSize()
            .disabled(model.active || model.stale || model.choosing)
            .confirmationDialog(
                "Compare the full list of \(count) large files?",
                isPresented: $prompt, titleVisibility: .visible
            ) {
                Button("Compare file contents") {
                    guard let requestedScan, model.scannedAt == requestedScan,
                        model.page == .large, model.panel == nil, !model.active, !model.isSample, !model.stale,
                        let current = model.report, current.rootDevice == report.rootDevice,
                        current.rootInode == report.rootInode, current.root.utf8.elementsEqual(report.root.utf8)
                    else { return }
                    // A repeat comparison drops the previous focus even if it is stopped.
                    focusedGroup = nil
                    model.compareFiles()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    verbatim:
                        "Tidekeep will read eligible local files of equal logical size, including files hidden by search or filters. Comparing their data byte by byte can take time. Nothing is uploaded, moved or changed.\n\n\(report.root)"
                )
            }
        }
        .padding(18).surface()
    }

    private func banner(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            TileIcon(symbol: symbol, tint: .iris, size: 44)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(detail).captionStyle().fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sizePreview(_ paired: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Before you compare") {
                Tag(text: "Metadata only", symbol: "lock.fill", tint: .lagoon)
            }
            Note(
                symbol: "ruler",
                text:
                    "\(paired) files share a nonzero logical size with another file. Their contents may still differ."
            )
            Note(
                symbol: "checkmark.shield",
                text:
                    "Tidekeep checks file identity and verifies matches byte by byte. You can stop at any time. All files stay in place."
            )
        }
        .padding(18).surface()
    }
}

private struct MatchReview: View {
    let model: Workspace
    let result: ComparisonReport
    @Binding var focusedGroup: String?

    @State private var query = ""
    @State private var order = ExplorerGroupOrder.size
    @State private var expanded: [String: Bool] = [:]
    @FocusState private var groupControlFocused: Bool
    @AccessibilityFocusState private var groupControlAnnounced: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var focusedMatch: ContentGroup? {
        guard let focusedGroup else { return nil }
        return result.groups.first { $0.id.utf8.elementsEqual(focusedGroup.utf8) }
    }

    private var headline: String {
        if result.compared == 0 { return "No files compared" }
        if result.groups.isEmpty { return "No matching data found" }
        let count = result.groups.count
        let files = result.groups.reduce(0) { $0 + $1.items.count }
        return "\(files) files in \(count) matching \(count == 1 ? "group" : "groups")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            summary
            if let group = focusedMatch {
                HStack {
                    Text("Showing the group selected in Browse").captionStyle()
                    Spacer()
                    Button("Show all groups") {
                        expanded[group.id] = true
                        focusedGroup = nil
                    }
                    .actionStyle()
                    .focused($groupControlFocused)
                    .accessibilityFocused($groupControlAnnounced)
                    .accessibilityHint("Shows all matching groups, including the one selected in Browse")
                    .onAppear {
                        groupControlFocused = true
                        groupControlAnnounced = true
                    }
                }
                groupCard(group, focused: true)
            } else if !result.groups.isEmpty {
                let matches = result.matchingGroups(query: query, root: model.origin, order: order)
                HStack(spacing: 12) {
                    FilterField(text: $query, placeholder: "Search matching paths")
                    Text(
                        "\(matches.count) of \(result.groups.count) \(result.groups.count == 1 ? "group" : "groups")"
                    )
                    .captionStyle()
                    Spacer(minLength: 0)
                    Picker("Group order", selection: $order) {
                        ForEach(ExplorerGroupOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().frame(width: 127)
                    .accessibilityLabel("Group order")
                }
                if matches.isEmpty {
                    HStack {
                        Text("No group contains this path.").captionStyle()
                        Button("Clear search") { query = "" }.actionStyle()
                    }
                    .frame(maxWidth: .infinity).padding(24).surface()
                } else {
                    ForEach(matches) { group in groupCard(group) }
                }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(headline) {
                Tag(text: "Read only", symbol: "lock.fill", tint: .lagoon)
            }
            HStack(spacing: 14) {
                stat(result.considered, "Considered", "Large files in the comparison list")
                Divider()
                stat(result.compared, "Compared", "Files checked after exclusions")
                Divider()
                stat(
                    result.unpaired, "Unpaired", "Files with no eligible peer of equal length were left unread")
                Divider()
                stat(
                    result.skipped, "Skipped", "Ineligible files or inconclusive checks",
                    tint: result.skipped > 0 ? .amber : .ink)
            }
            .fixedSize(horizontal: false, vertical: true)
            if model.isSample {
                Note(
                    text:
                        "The example includes files with unique sizes and one skipped file to show how incomplete checks appear."
                )
            } else if result.skipped > 0 {
                Note(
                    symbol: "exclamationmark.triangle",
                    text:
                        "Skipped files can include changed, inaccessible or unsupported items and inconclusive checks.",
                    tint: .amber)
            }
            if !result.groups.isEmpty {
                Note(
                    text:
                        "A match means the file data was equal byte for byte at comparison time. Resource forks, metadata and each file’s purpose can differ. Copies may share disk space."
                )
            } else if result.unpaired > 0 {
                Note(text: "Files without an eligible peer of the same logical size were left unread.")
            }
        }
        .padding(18).surface()
    }

    private func stat(_ count: Int, _ title: String, _ detail: String, tint: Color = .ink) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(count.formatted()).font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(tint).monospacedDigit()
            Text(title).captionStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(detail)).help(detail)
    }

    private func groupCard(_ group: ContentGroup, focused: Bool = false) -> some View {
        let open =
            expanded[group.id] ?? (focused || (group.id == result.groups.first?.id && group.items.count <= 5))
        let examples = group.items.prefix(3).map { ExplorerPath.name($0.path) }.joined(separator: " · ")
        let names = group.items.count > 3 ? examples + " · and \(group.items.count - 3) more" : examples
        let size = Format.size(group.logicalBytes)
        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    expanded[group.id] = !open
                }
            } label: {
                HStack(spacing: 12) {
                    TileIcon(symbol: "doc.on.doc.fill", tint: .lagoon, size: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(group.items.count) files").font(.headline)
                        Text(verbatim: names).captionStyle().lineLimit(1).truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(size) logical each").fontWeight(.semibold)
                        Text("\(group.logicalBytes.formatted()) \(group.logicalBytes == 1 ? "byte" : "bytes")")
                            .captionStyle()
                    }
                    .monospacedDigit().fixedSize()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(16).multilineTextAlignment(.leading)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(
                "\(group.items.count) files, \(group.logicalBytes.formatted()) logical bytes each, \(names)"
            )
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(open ? "Hide paths" : "Show all paths and allocated sizes")

            if open {
                ForEach(group.items) { item in
                    Divider().padding(.horizontal, 16)
                    member(item)
                }
            }
        }
        .surface(16)
    }

    private func fullPath(_ item: Item) -> String {
        ExplorerPath.full(root: model.origin, path: item.path)
    }

    private func member(_ item: Item) -> some View {
        let kind = ExplorerKind.classify(item.path)
        return HStack(spacing: 12) {
            TileIcon(symbol: kind.symbol, tint: kind.tint, size: 32)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: ExplorerPath.name(item.path)).fontWeight(.semibold)
                    .lineLimit(1).truncationMode(.middle)
                Text(verbatim: fullPath(item)).font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Format.size(item.bytes)).fontWeight(.semibold).monospacedDigit()
                Text("Allocated").captionStyle()
            }
            .fixedSize().accessibilityElement(children: .combine)
            .help("\(item.bytes.formatted()) allocated bytes")
            if !model.isSample { RevealButton(model: model, path: item.path) }
        }
        .padding(.vertical, 13).padding(.horizontal, 18)
    }
}
