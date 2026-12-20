import SwiftUI
import TideCore

struct MapAllocationRow: View {
    let model: Workspace
    let item: Item
    let name: String
    let path: String
    let total: UInt64
    let tint: Color
    let enters: Bool
    let open: () -> Void

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 9) {
            if enters {
                Button(action: open) { details }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Explore \(name)")
                    .accessibilityValue("\(Format.size(item.bytes)), \(share)")
                    .accessibilityHint(
                        item.children.isEmpty ? "Measure this folder in read-only mode" : "Show folder contents"
                    )
            } else {
                details.accessibilityElement(children: .combine)
            }
            if !model.isSample && !model.stale {
                RevealButton(model: model, path: path)
            }
        }
        .padding(.horizontal, 7).frame(height: 36)
        .background(hovered && enters ? Color.soft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .onHover { hovered = $0 }
    }

    private var fraction: Double { Double(item.bytes) / Double(max(1, total)) }
    private var share: String { fraction.formatted(.percent.precision(.fractionLength(1))) }

    private var details: some View {
        HStack(spacing: 11) {
            if item.directory {
                PocketFolder(tint: tint, open: hovered, side: 20)
            } else {
                Image(systemName: "doc.fill").foregroundStyle(tint).frame(width: 20)
            }
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Capsule().fill(Color.soft).frame(width: 74, height: 5)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint.gradient).frame(width: 74 * min(fraction, 1))
                }
                .accessibilityHidden(true)
            Text(Format.size(item.bytes)).monospacedDigit().frame(width: 82, alignment: .trailing)
            Text(share).captionStyle().monospacedDigit().frame(width: 58, alignment: .trailing)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.ocean).opacity(enters ? 1 : 0).accessibilityHidden(true)
        }
        .frame(height: 36).contentShape(Rectangle())
        .help(ExplorerPath.full(root: model.origin, path: path))
    }
}
