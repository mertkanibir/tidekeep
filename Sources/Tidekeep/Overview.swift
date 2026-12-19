import SwiftUI
import TideCore

struct Overview: View {
    let model: Workspace
    var body: some View {
        if let report = model.report {
            let visible = Array(report.items.prefix(6))
            VStack(alignment: .leading, spacing: 0) {
                if visible.isEmpty {
                    EmptyPanel(
                        model: model, symbol: "folder", title: "No measured entries",
                        description: "Check scan coverage for unreadable and excluded locations.")
                } else {
                    ForEach(visible.indices, id: \.self) { index in
                        let item = visible[index]
                        OverviewRow(
                            model: model, item: item, maximum: report.items.first?.bytes ?? 0,
                            total: report.bytes)
                        if index + 1 < visible.count {
                            Rectangle().fill(Color.ink.opacity(0.11)).frame(height: 1).padding(.leading, 55)
                        }
                    }
                    if report.items.count > 6 {
                        Button {
                            model.navigate(.map)
                        } label: {
                            HStack(spacing: 7) {
                                Text("See all \(report.items.count) entries in Map")
                                Image(systemName: "arrow.right")
                            }
                        }.actionStyle().padding(.top, 16)
                    }
                }
                if let earlier = model.previousReport {
                    Divider().padding(.vertical, 20)
                    Changes(earlier: earlier, later: report)
                }
            }
        }
    }
}

private struct OverviewRow: View {
    var model: Workspace
    let item: Item
    let maximum: UInt64
    let total: UInt64
    @Environment(\.compactStage) private var compact
    @State private var hover = false
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var permitsMap: Bool {
        item.directory && (!model.isSample || !item.children.isEmpty) && !model.stale
    }
    private var fraction: Double { Double(item.bytes) / Double(max(maximum, 1)) }
    private var share: String {
        (Double(item.bytes) / Double(max(total, 1))).formatted(.percent.precision(.fractionLength(1)))
    }
    var body: some View {
        Button {
            if permitsMap { model.explore(item) } else { model.reveal(item.path) }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: item.directory ? "folder.fill" : "doc.fill")
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: item.directory ? 27 : 23, weight: .regular))
                    .foregroundStyle(
                        .linearGradient(
                            colors: [Color(hex: 0x69d6ff), Color(hex: 0x2085fc), Color(hex: 0x1660d7)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: Color(hex: 0x0068df).opacity(0.18), radius: 2, y: 2)
                    .frame(width: 35)
                    .scaleEffect(hover && !reduce ? 1.08 : 1)
                Text(item.path).font(.system(size: 16, weight: .medium)).foregroundStyle(Color.ink)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(minWidth: 126, maxWidth: .infinity, alignment: .leading)
                GeometryReader { bar in
                    Capsule().fill(Color.ink.opacity(0.10))
                        .overlay(alignment: .leading) {
                            Capsule().fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x128bff), Color(hex: 0x125dff)], startPoint: .leading,
                                    endPoint: .trailing)
                            )
                            .frame(width: bar.size.width * (visible || reduce ? min(fraction, 1) : 0))
                            .shadow(color: Color.cyan.opacity(hover ? 0.42 : 0), radius: 6)
                        }
                }.frame(minWidth: 112, maxWidth: 246).frame(height: hover && !reduce ? 10 : 8)
                Text(Format.size(item.bytes)).monospacedDigit().font(.system(size: 15, weight: .medium))
                    .frame(width: 88, alignment: .trailing)
                Image(systemName: permitsMap ? "chevron.right" : "arrow.up.forward").font(
                    .system(size: 12, weight: .semibold)
                )
                .foregroundStyle(hover ? Color.ocean : Color.muted).frame(width: 14)
            }
            .padding(.horizontal, 4)
            .frame(height: compact ? 55 : 68)
            .background(hover ? Color.card.opacity(0.36) : .clear, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!permitsMap && (model.isSample || model.stale))
        .onAppear { withAnimation(reduce ? nil : .smooth(duration: 0.57)) { visible = true } }
        .onHover { inside in
            hover = inside
            guard model.page == .overview else { return }
            model.focus.inspect(.overview, item.path, item.bytes, of: total, inside: inside)
        }
        .animation(reduce ? nil : .snappy(duration: 0.22), value: hover)
        .help(item.path + " · " + share + " of measured allocation")
        .accessibilityLabel((permitsMap ? "Explore " : "Reveal in Finder ") + item.path)
        .accessibilityValue(Format.size(item.bytes) + ", " + share)
    }
}
