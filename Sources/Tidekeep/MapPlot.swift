import SwiftUI
import TideCore

/// One accessible, keyboard-operable legend serves both representations.
/// Keep the final hit regions throughout the short drawing animation.
struct MapPlot: View {
    let slices: [StorageSlice]
    let total: UInt64
    let rings: Bool
    let highlight: StorageSlice?
    @Binding var hover: Int?
    let label: (StorageSlice) -> String
    let pick: (StorageSlice) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false

    var body: some View {
        Group {
            if rings { ring } else { tiles }
        }
        .accessibilityHidden(true)
        .onAppear { visible = true }
    }

    private func entrance(_ index: Int) -> Animation? {
        reduce ? nil : .easeOut(duration: 0.32).delay(0.026 * Double(index))
    }

    private func highlight(_ index: Int, inside: Bool) {
        if inside { hover = index } else if hover == index { hover = nil }
    }

    private var ring: some View {
        ZStack {
            ForEach(slices) { slice in
                let active = slice.id == highlight?.id
                let gap = slices.count == 1 ? 0 : min(0.002, slice.fraction * 0.08)
                let start = slice.start + gap
                let end = slice.end - gap
                let curve = Circle().trim(from: start, to: end)
                Circle().trim(from: start, to: visible || reduce ? end : start)
                    .stroke(Color.plot[slice.id], style: StrokeStyle(lineWidth: active ? 47 : 38))
                    .animation(entrance(slice.id), value: visible)
                    .contentShape(curve.stroke(lineWidth: 48))
                    .rotationEffect(.degrees(-90))
                    .opacity(highlight == nil || active ? 1 : 0.52)
                    .onHover { highlight(slice.id, inside: $0) }
                    .onTapGesture { pick(slice) }
            }
            VStack(spacing: 4) {
                Text(highlight.map(label) ?? "Allocated")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.muted)
                    .lineLimit(1).truncationMode(.middle)
                Text(Format.size(highlight?.bytes ?? total))
                    .font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(reduce ? .identity : .numericText())
                if let highlight {
                    Text(highlight.fraction.formatted(.percent.precision(.fractionLength(1))))
                        .captionStyle()
                }
            }
            .frame(width: 154).allowsHitTesting(false)
        }
        .frame(width: 239, height: 239)
    }

    private var tiles: some View {
        GeometryReader { geometry in
            let boxes = StorageSlice.rectangles(slices, in: CGRect(origin: .zero, size: geometry.size))
            ForEach(slices) { slice in
                let box = boxes[slice.id]
                let active = slice.id == highlight?.id
                if box.width > 4 && box.height > 4 {
                    let tile = RoundedRectangle(cornerRadius: min(12, box.height * 0.2))
                    tile.fill(Color.plot[slice.id])
                        .overlay { tile.fill(Color(hex: 0x201442).opacity(0.33)) }
                        .overlay(alignment: .bottomLeading) {
                            if box.width > 61 && box.height > 29 {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(label(slice)).font(
                                        .system(size: 12, weight: .semibold, design: .rounded))
                                    if box.height > 56 { Text(Format.size(slice.bytes)).font(.caption) }
                                }
                                .foregroundStyle(.white).lineLimit(1).padding(9)
                            }
                        }
                        .frame(width: box.width - 4, height: box.height - 4)
                        .scaleEffect(visible || reduce ? 1 : 0.88)
                        .opacity(visible || reduce ? 1 : 0)
                        .animation(entrance(slice.id), value: visible)
                        .opacity(highlight == nil || active ? 1 : 0.6)
                        .contentShape(tile)
                        .onTapGesture { pick(slice) }
                        .onHover { highlight(slice.id, inside: $0) }
                        .position(x: box.midX, y: box.midY)
                }
            }
        }
    }
}
