import SwiftUI
import TideCore

/// A disclosure reads only the original scan record. Neither the displayed
/// absolute path nor its filename is ever passed back to Finder.
struct ExplorerFileRow: View {
    let model: Workspace
    let item: Item
    let metric: ExplorerMetric
    let total: UInt64
    let expanded: Bool
    let toggle: () -> Void
    @Binding var folder: String
    @Binding var selectedKind: ExplorerKind?
    let group: ContentGroup?
    let showGroup: (String) -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var kind: ExplorerKind { ExplorerKind.classify(item.path) }
    private var fullPath: String { ExplorerPath.full(root: model.origin, path: item.path) }
    private var share: Double {
        total == 0 ? 0 : min(1, Double(metric.size(of: item)) / Double(total))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: toggle) {
                    HStack(spacing: 12) {
                        TileIcon(symbol: kind.symbol, tint: kind.tint, size: 36)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 7) {
                                Text(verbatim: ExplorerPath.name(item.path))
                                    .font(.system(size: 13.5, weight: .semibold))
                                if let group {
                                    Tag(
                                        text: "\(group.items.count) matched", symbol: "doc.on.doc.fill",
                                        tint: .lagoon)
                                }
                            }
                            Text(verbatim: fullPath)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color.muted)
                        }
                        .multilineTextAlignment(.leading)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        sizeColumn(.allocated)
                        sizeColumn(.logical)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(expanded ? Color.ocean : Color.muted)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 17)
                    }
                    .frame(minHeight: 68)
                }
                .buttonStyle(PressStyle())
                .help(fullPath)
                .accessibilityLabel(Text(verbatim: fullPath))
                .accessibilityValue(Text(accessibleDetails))
                .accessibilityHint(expanded ? "Collapse file details" : "Expand file details")
                if !model.isSample { RevealButton(model: model, path: item.path) }
            }
            if expanded {
                details.transition(reduce ? .identity : .opacity)
            }
        }
        .padding(.horizontal, 18)
        .background(expanded ? kind.tint.opacity(0.055) : hovered ? Color.soft.opacity(0.55) : Color.clear)
        .onHover { inside in
            hovered = inside
            if model.page == .large {
                model.focus.inspect(
                    .large, ExplorerPath.name(item.path), metric.size(of: item), of: total, inside: inside)
            }
        }
    }

    private var accessibleDetails: String {
        let sizes = "\(Format.size(item.bytes)) allocated, \(Format.size(item.logical)) logical"
        let match = group.map { ", in a group of \($0.items.count) matching files" } ?? ""
        return "\(kind.rawValue), \(sizes)\(match), \(expanded ? "expanded" : "collapsed")"
    }

    private func sizeColumn(_ column: ExplorerMetric) -> some View {
        let primary = metric == column
        return VStack(alignment: .trailing, spacing: 5) {
            Text(Format.size(column.size(of: item)))
                .font(.system(size: 13, weight: primary ? .semibold : .regular))
                .foregroundStyle(primary ? Color.ink : Color.muted).monospacedDigit()
            Text(column.rawValue).font(.system(size: 11)).foregroundStyle(Color.muted)
        }
        .frame(width: 89, alignment: .trailing)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: fullPath)
                .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11).background(Color.card, in: RoundedRectangle(cornerRadius: 9))
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                measurement("Allocated", item.bytes)
                measurement("Logical", item.logical)
                if let seconds = item.modified {
                    GridRow {
                        Text("Modified").foregroundStyle(Color.muted)
                        Text(
                            Date(timeIntervalSince1970: Double(seconds)),
                            format: .dateTime.year().month().day().hour().minute().second())
                    }
                }
            }.font(.system(size: 12.5))
            if total > 0 {
                let fraction = Format.explorerShare(share)
                HStack(spacing: 12) {
                    Text("\(fraction) of \(metric.rawValue.lowercased()) size in the full list")
                        .captionStyle().monospacedDigit()
                    GeometryReader { proxy in
                        Capsule().fill(Color.soft)
                            .overlay(alignment: .leading) {
                                Capsule().fill(kind.tint.gradient).frame(width: share * proxy.size.width)
                            }
                    }
                    .frame(height: 6).accessibilityHidden(true)
                }
            }
            HStack(spacing: 19) {
                Button {
                    selectedKind = selectedKind == kind ? nil : kind
                } label: {
                    Label(
                        selectedKind == kind ? "Clear type filter" : "Filter by \(kind.rawValue)",
                        systemImage: kind.symbol)
                }
                if let group {
                    Button {
                        showGroup(group.id)
                    } label: {
                        Label("View matching group", systemImage: "doc.on.doc")
                    }
                }
                let parent = ExplorerPath.parent(item.path)
                if !parent.isEmpty {
                    let scoped = folder.utf8.elementsEqual(parent.utf8)
                    Button {
                        folder = scoped ? "" : parent
                    } label: {
                        Label(scoped ? "All folders" : "Filter to this folder", systemImage: "folder")
                    }
                    .help(ExplorerPath.full(root: model.origin, path: parent))
                }
            }
            .actionStyle()
        }
        .padding(.bottom, 17)
    }

    private func measurement(_ name: String, _ bytes: UInt64) -> some View {
        GridRow {
            Text(name).foregroundStyle(Color.muted)
            Text("\(bytes.formatted()) \(bytes == 1 ? "byte" : "bytes")").monospacedDigit().textSelection(
                .enabled)
        }
    }
}
