import SwiftUI
import TideCore

struct Overview: View {
    let model: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            CapacityScene(volume: model.volume)
            if let report = model.report {
                scanSummary(report)
            } else {
                GettingStarted(model: model)
            }
        }
    }

    @ViewBuilder private func scanSummary(_ report: ScanReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(model.folderName) {
                if !report.complete || report.skipped > 0 {
                    Button {
                        model.panel = .coverage
                    } label: {
                        Tag(
                            text: report.complete ? "\(report.skipped) skipped" : "Partial scan",
                            symbol: "info.circle", tint: report.complete ? .muted : .amber)
                    }.buttonStyle(PressStyle())
                }
                if !model.eligible.isEmpty {
                    Button("Plan a target") { model.navigate(.planner) }.actionStyle()
                }
                if let when = model.scannedAt {
                    Text("Scanned \(when, style:.relative) ago").captionStyle()
                }
            }
            HStack(spacing: 13) {
                Stat(
                    title: "Allocated", value: Format.size(report.bytes),
                    caption: "\(report.files.formatted()) files",
                    symbol: "chart.pie.fill", tint: .ocean
                ) { model.navigate(.map) }
                Stat(
                    title: "Developer", value: Format.size(report.candidates.reduce(0) { $0 + $1.bytes }),
                    caption: "\(report.candidates.count) cache folders",
                    symbol: "chevron.left.forwardslash.chevron.right", tint: .iris
                ) {
                    model.navigate(.caches)
                }
                Stat(
                    title: "Reviewable", value: Format.size(model.eligible.reduce(0) { $0 + $1.bytes }),
                    caption: "\(model.eligible.count) eligible", symbol: "tray.full.fill", tint: .lagoon
                ) {
                    model.navigate(.caches)
                }
            }
        }
        if let earlier = model.previousReport {
            Changes(earlier: earlier, later: report)
        }
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle("Storage breakdown") {
                Button {
                    model.navigate(.map)
                } label: {
                    Label("Open map", systemImage: "arrow.up.right")
                }.actionStyle()
            }
            if report.bytes > 0 {
                CompositionBar(items: report.items, total: report.bytes)
            } else {
                Text("No allocated files found. Check scan coverage for exclusions.").captionStyle()
            }
        }.padding(22).surface()
        Note(
            text:
                "Allocated size can include shared blocks. It’s an estimate of storage in this folder, not a promise of free space."
        )
    }
}

private struct CapacityScene: View {
    let volume: VolumeInfo
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var arrived = false
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Harbor()
                VStack(alignment: .leading, spacing: 0) {
                    Label(volume.name, systemImage: "internaldrive.fill")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    if volume.total > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Format.size(volume.available)).font(
                                .system(size: 43, weight: .bold, design: .rounded)
                            )
                            .tracking(-1.15).monospacedDigit()
                            Text("available").font(.system(size: 16, weight: .medium))
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).padding(.top, 10)
                        GeometryReader { bar in
                            Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) {
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x50caff), Color(hex: 0x7ef0d8)],
                                        startPoint: .leading, endPoint: .trailing)
                                )
                                .frame(width: bar.size.width * (arrived || reduce ? volume.fraction : 0))
                            }
                        }
                        .frame(height: 8).padding(.top, 23)
                        .accessibilityHidden(true)
                        HStack {
                            Text("\(Format.size(volume.used)) used")
                            Spacer()
                            Text("\(Format.size(volume.total)) total")
                        }
                        .foregroundStyle(.white.opacity(0.87)).font(.system(size: 12.5, weight: .medium))
                        .padding(.top, 9)
                    } else {
                        Text("Disk capacity unavailable").font(.title2.bold()).padding(.top, 20)
                    }
                }
                .foregroundStyle(.white)
                .frame(width: min(342, geo.size.width * 0.43), alignment: .leading)
                .padding(.leading, 30)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .shadow(color: Color(hex: 0x0a365f).opacity(0.12), radius: 8, y: 4)
        }.frame(height: 223)
            .onAppear { withAnimation(reduce ? nil : .easeOut(duration: 0.85)) { arrived = true } }
    }
}

private struct Stat: View {
    var title: String
    var value: String
    var caption: String
    var symbol: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    TileIcon(symbol: symbol, tint: tint, size: 32)
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
                }
                Text(value).font(.system(size: 25, weight: .bold, design: .rounded)).monospacedDigit()
                Text(caption).captionStyle()
            }.padding(17).surface(16, interactive: true)
        }.buttonStyle(PressStyle())
    }
}

private struct GettingStarted: View {
    let model: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Start exploring") {
                Tag(text: "On this Mac", symbol: "lock.fill", tint: .lagoon)
            }
            HStack(spacing: 15) {
                StartTile(
                    subject: .downloads, tint: .ocean, title: "Explore Downloads",
                    detail: "Find large downloads and check for duplicate files.",
                    action: { model.choose(.downloads) })
                StartTile(
                    subject: .xcode, tint: .iris, title: "Inspect Xcode",
                    detail: "Explore indexes in your DerivedData folder.", action: { model.choose(.xcode) })
                StartTile(
                    subject: .sample, tint: .lagoon, title: "Try a sample",
                    detail: "Walk through a cleanup with simulated projects.", action: { model.showExample() })
            }
        }
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle("How review works")
            HStack(alignment: .top, spacing: 22) {
                Hint(
                    symbol: "scope", title: "Scan locally",
                    text: "Drop a folder here or choose Scan folder. Results stay on your Mac.")
                Hint(
                    symbol: "pin.fill", title: "Protect active work",
                    text: "Pin caches you want to keep, even on future scans.")
                Hint(
                    symbol: "checkmark.shield.fill", title: "Recheck first",
                    text: "Changed caches stop the move. Only you decide what goes to Trash.")
            }
        }
        .padding(21).surface()
    }
}

private struct StartTile: View {
    var subject: QuickArtwork.Subject
    var tint: Color
    var title: String
    var detail: String
    var action: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    QuickArtwork(subject: subject, raised: hover && !reduce).padding(.leading, -4)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(hover ? tint : Color.muted)
                        .offset(x: hover && !reduce ? 2 : 0, y: hover && !reduce ? -2 : 0)
                }
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(detail).captionStyle().lineSpacing(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            }
            .padding(19)
            .background(alignment: .topLeading) {
                RadialGradient(
                    colors: [tint.opacity(hover ? 0.115 : 0.055), .clear],
                    center: UnitPoint(x: 0.2, y: 0.1), startRadius: 2, endRadius: 145
                )
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            .surface(18, interactive: true)
        }
        .buttonStyle(PressStyle()).onHover { hover = $0 }
        .animation(reduce ? nil : .spring(duration: 0.24), value: hover)
    }
}

private struct Hint: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.ink)
            Text(text).captionStyle().lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CompositionBar: View {
    let items: [Item]
    let total: UInt64
    @State private var focus: Int?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var arrived = false

    var body: some View {
        let first = items.filter { $0.bytes > 0 }.prefix(4)
        let remainder = total - min(total, first.reduce(0) { $0 + $1.bytes })
        let segments =
            Array(first)
            + (remainder == 0
                ? [] : [Item(path: "Other", bytes: remainder, logical: 0, files: 0, directory: false)])
        VStack(spacing: 18) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(segments.indices, id: \.self) { i in
                        let width: CGFloat =
                            CGFloat(segments[i].bytes) / CGFloat(max(total, 1)) * geo.size.width
                        Rectangle().fill(Color.plot[i].gradient)
                            .frame(width: width)
                            .overlay(alignment: .trailing) {
                                if i + 1 < segments.count { Color.card.frame(width: 2) }
                            }
                            .opacity(focus == nil || focus == i ? 1 : 0.45)
                            .onHover { focus = $0 ? i : nil }
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().scaleEffect(x: arrived || reduce ? 1 : 0, anchor: .leading)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }.frame(height: 23)
            HStack(spacing: 10) {
                ForEach(segments.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            Circle().fill(Color.plot[i]).frame(width: 9, height: 9)
                            Text(segments[i].path).font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Text(Format.size(segments[i].bytes))
                            .font(.system(size: 14, weight: .semibold, design: .rounded)).padding(.leading, 16)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .onHover { focus = $0 ? i : nil }
                }
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.13), value: focus)
        .onAppear { withAnimation(reduce ? nil : .smooth(duration: 0.70)) { arrived = true } }
    }
}
