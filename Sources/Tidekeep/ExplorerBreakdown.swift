import SwiftUI
import TideCore

extension ExplorerKind {
    var symbol: String {
        switch self {
        case .video: "film.fill"
        case .image: "photo.fill"
        case .audio: "waveform"
        case .archive: "archivebox.fill"
        case .document: "doc.text.fill"
        case .diskImage: "externaldrive.fill"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .other: "doc.fill"
        }
    }

    var tint: Color {
        switch self {
        case .video: .ocean
        case .image: .lagoon
        case .audio: .iris
        case .archive: .amber
        case .document: .coral
        case .diskImage: .adaptive(0x176884, 0x76d2ff)
        case .developer: .adaptive(0x526d16, 0xb9d87b)
        case .other: .muted
        }
    }
}

/// The chart always represents the whole large-file list. Selection only filters the rows below it.
struct ExplorerBreakdown: View {
    let totals: ExplorerTotals
    let slices: [ExplorerSlice]
    @Binding var metric: ExplorerMetric
    @Binding var selection: ExplorerKind?

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hovered: ExplorerKind?
    @State private var appeared = false

    var body: some View {
        // Scale all segments together, even when an aggregate byte counter has saturated.
        let scale = slices.reduce(0.0) { $0 + Double($1.totals[metric]) }
        VStack(alignment: .leading, spacing: 12) {
            header
            if scale > 0 {
                band(scale: scale)
                    .id(metric)
                    .transition(.opacity)
            } else {
                Text("No \(metric.rawValue.lowercased()) bytes in these files.")
                    .captionStyle().frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.soft, in: RoundedRectangle(cornerRadius: 12))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 204), spacing: 8)], spacing: 4) {
                ForEach(slices) { slice in
                    legendButton(slice, scale: scale)
                }
            }
        }
        .padding(18).surface()
        .animation(reduce ? nil : .snappy(duration: 0.17), value: hovered)
        .animation(reduce ? nil : .snappy(duration: 0.2), value: selection)
        .animation(reduce ? nil : .smooth(duration: 0.28), value: metric)
        .onAppear { appeared = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("File types").font(.system(size: 18, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(
                    "\(fileCount(totals.count))  ·  \(Format.size(totals.allocated)) allocated  ·  \(Format.size(totals.logical)) logical"
                )
                .captionStyle().monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if selection != nil {
                Button("Show all types") { selection = nil }.actionStyle()
            }
            Picker("File size measure", selection: $metric) {
                ForEach(ExplorerMetric.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 178)
            .accessibilityLabel("File size measure")
            .help("Allocated size counts storage blocks. Logical size is the length of the file data.")
        }
    }

    private func band(scale: Double) -> some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(slices) { slice in
                    let share = Double(slice.totals[metric]) / scale
                    let width = geometry.size.width * share
                    let focus = hovered ?? selection
                    let kind = slice.kind
                    Rectangle().fill(kind.tint.gradient)
                        .overlay {
                            if width >= 36 {
                                HStack(spacing: 7) {
                                    Image(systemName: kind.symbol)
                                    if width >= 90 {
                                        Text(Format.explorerShare(share)).monospacedDigit()
                                    }
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.card)
                            }
                        }
                        .frame(width: width)
                        .overlay(alignment: .leading) {
                            if kind != slices.first?.kind && width > 3 {
                                Color.card.frame(width: 1.5)
                            }
                        }
                        .opacity(focus == nil || focus == kind ? 1 : 0.55)
                        .contentShape(Rectangle())
                        .onHover { hover(kind, inside: $0) }
                        .onTapGesture { toggle(kind) }
                }
            }
            .overlay {
                ZStack {
                    ExplorerWave(phase: appeared || reduce ? 0.65 : 0).fill(.white.opacity(0.15))
                    ExplorerWave(phase: appeared || reduce ? 0 : 0.45).fill(.white.opacity(0.12)).offset(y: 6)
                }
                .animation(reduce ? nil : .smooth(duration: 0.85), value: appeared)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .mask(alignment: .leading) {
                Rectangle().scaleEffect(x: appeared || reduce ? 1 : 0, anchor: .leading)
                    .animation(reduce ? nil : .easeOut(duration: 0.5), value: appeared)
            }
        }
        .frame(height: 46)
        // Every segment has a full-size, keyboard-accessible button, even for zero-byte types.
        .accessibilityHidden(true)
    }

    private func legendButton(_ slice: ExplorerSlice, scale: Double) -> some View {
        let kind = slice.kind
        let selected = selection == kind
        let amount = Format.size(slice.totals[metric])
        let count = fileCount(slice.totals.count)
        let share = scale > 0 ? Format.explorerShare(Double(slice.totals[metric]) / scale) : "—"
        return Button {
            toggle(kind)
        } label: {
            HStack(spacing: 8) {
                TileIcon(symbol: selected ? "checkmark.circle.fill" : kind.symbol, tint: kind.tint, size: 29)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.rawValue).fontWeight(.semibold)
                    Text(count).captionStyle()
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(amount).fontWeight(.semibold)
                    Text(share).captionStyle()
                }.monospacedDigit()
            }
            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal, 8).frame(height: 44)
            .background(
                selected ? kind.tint.opacity(0.09) : hovered == kind ? Color.soft : .clear,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? kind.tint : .clear)
            }
        }
        .buttonStyle(PressStyle())
        .onHover { hover(kind, inside: $0) }
        .help(selected ? "Show all types" : "Filter the list by \(kind.rawValue.lowercased())")
        .accessibilityLabel(Text(kind.rawValue))
        .accessibilityValue(Text("\(count), \(amount) \(metric.rawValue.lowercased()), \(share)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? "Shows all file types" : "Filters the list to this type")
    }

    private func hover(_ kind: ExplorerKind, inside: Bool) {
        if inside { hovered = kind } else if hovered == kind { hovered = nil }
    }

    private func toggle(_ kind: ExplorerKind) {
        selection = kind == selection ? nil : kind
    }

    private func fileCount(_ count: Int) -> String {
        count == 1 ? "1 file" : "\(count.formatted()) files"
    }
}

extension Format {
    static func explorerShare(_ share: Double) -> String {
        if share > 0 && share < 0.001 { return "<" + 0.001.formatted(.percent) }
        if share > 0.999 && share < 1 { return ">" + 0.999.formatted(.percent) }
        return share.formatted(.percent.precision(.fractionLength(0...1)))
    }
}

/// A light reflection across the entire band, independent of the measured widths.
private struct ExplorerWave: Shape {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let period = rect.width / 4
        let start = rect.minX + period * (phase - 1)
        let y = rect.minY + rect.height * 0.8
        var path = Path()
        path.move(to: CGPoint(x: start, y: y))
        for index in 0..<5 {
            let x = start + CGFloat(index) * period
            path.addCurve(
                to: CGPoint(x: x + period, y: y),
                control1: CGPoint(x: x + period * 0.33, y: y - 16),
                control2: CGPoint(x: x + period * 0.67, y: y + 16))
        }
        path.addLine(to: CGPoint(x: start + 5 * period, y: rect.maxY))
        path.addLine(to: CGPoint(x: start, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
