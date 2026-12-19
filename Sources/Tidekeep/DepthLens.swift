import SwiftUI
import TideCore

/// The instrument lives outside the detail surface. A pointer preview is local
/// to the tool that produced it and can never affect a cleanup selection.
@MainActor @Observable final class OceanFocus {
    struct Reading: Equatable {
        let bytes: UInt64
        let label: String
        let maximum: UInt64
        var ratio: Double { maximum == 0 ? 0 : min(1, Double(bytes) / Double(maximum)) }
    }
    var preview: Reading?
    var quickMatch: Reading?
    var owner: Page?
    var mapLevel: Reading?
    var planGoal: UInt64?
    var projected: UInt64 = 0
    var fileScope: Reading?

    func inspect(_ page: Page, _ label: String, _ bytes: UInt64, of maximum: UInt64, inside: Bool) {
        if inside {
            preview = Reading(bytes: bytes, label: label, maximum: maximum)
            owner = page
        } else if owner == page, preview?.label == label {
            clearPreview()
        }
    }

    func clearPreview() {
        preview = nil
        owner = nil
    }

    func value(for model: Workspace) -> Reading {
        if model.job == .scan {
            return Reading(bytes: model.bytes, label: "Measured", maximum: model.volume.total)
        }
        guard let report = model.report else {
            return Reading(bytes: model.volume.available, label: "Available", maximum: model.volume.total)
        }
        if case .details(let cache) = model.panel {
            return Reading(bytes: cache.bytes, label: cache.project, maximum: report.bytes)
        }
        if case .quickOpen = model.panel, let quickMatch { return quickMatch }
        if let preview, owner == model.page, !model.active && !model.showingInspector { return preview }
        let size = report.bytes
        switch model.page {
        case .review:
            return Reading(bytes: model.selectedBytes, label: "Selected", maximum: size)
        case .planner:
            if let planGoal {
                return Reading(bytes: planGoal, label: "Move target", maximum: max(planGoal, projected))
            }
        case .caches:
            if !model.selected.isEmpty {
                return Reading(
                    bytes: model.selectedBytes, label: "Selected",
                    maximum: model.eligible.reduce(0) { $0 + $1.bytes })
            }
            return Reading(
                bytes: model.eligible.reduce(0) { $0 + $1.bytes }, label: "Reviewable", maximum: size)
        case .pins:
            let pinned = report.candidates.filter { model.protected.contains($0.path) }
            return Reading(bytes: pinned.reduce(0) { $0 + $1.bytes }, label: "Protected", maximum: size)
        case .history:
            if let result = model.result {
                return Reading(
                    bytes: result.allocation, label: result.simulated ? "Simulated move" : "Moved to Trash",
                    maximum: size)
            }
        case .large:
            if let fileScope { return fileScope }
            return Reading(
                bytes: report.largeFiles.reduce(0) { $0 + $1.bytes }, label: "Largest files", maximum: size)
        case .map: if let mapLevel { return mapLevel }
        default: break
        }
        return Reading(bytes: size, label: "Folder size", maximum: model.volume.used)
    }
}

struct DepthLens: View {
    let model: Workspace
    let diameter: CGFloat
    let focused: Bool
    var showsReading = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme
    @AppStorage("animateWater") private var animate = true
    @State private var entry = false
    var body: some View {
        let reading = model.focus.value(for: model)
        let animated = !reduce && animate
        let orbit = diameter * 1.08
        let planning =
            model.page == .planner && model.focus.planGoal != nil && model.focus.quickMatch == nil
            && !model.active && model.panel?.placement != .detail
        let denominator = Double(max(1, reading.maximum))
        let fraction = planning ? min(1, Double(model.selectedBytes) / denominator) : reading.ratio
        let predicted = min(1, Double(model.focus.projected) / denominator)
        ZStack {
            Circle().fill(.black.opacity(0.17)).frame(width: diameter, height: diameter).shadow(
                color: Color(hex: 0x002053).opacity(0.54), radius: 25, y: 12)
            Image(nsImage: scheme == .dark ? OceanArt.moon : OceanArt.lens).resizable().scaledToFit()
                .id(scheme)
                .transition(.opacity)
                .animation(reduce ? nil : .smooth(duration: 0.6), value: scheme)
                .frame(width: diameter * 1.103, height: diameter * 1.103)
                .offset(x: diameter * 0.002, y: -diameter * 0.002)
                .saturation(scheme == .dark ? 0.98 : 0.93)
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
            Circle().fill(
                RadialGradient(
                    colors: [Color(hex: 0x001237).opacity(0.56), Color(hex: 0x082548).opacity(0.26), .clear],
                    center: UnitPoint(x: 0.49, y: 0.6), startRadius: diameter * 0.1, endRadius: diameter * 0.49)
            ).frame(width: diameter, height: diameter)
            Circle().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.95), .white.opacity(0.26), .white.opacity(0.77)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4
            ).frame(width: diameter, height: diameter)
            // The hash marks and arc encode the current measurement.
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for i in 0..<120 {
                    let a = CGFloat(i) * CGFloat.pi / 60
                    let u = sin(a)
                    let v = -cos(a)
                    let r = size.width * 0.465
                    let length: CGFloat = i % 30 == 0 ? 13 : i % 5 == 0 ? 8 : 4
                    var line = Path()
                    line.move(to: CGPoint(x: c.x + u * r, y: c.y + v * r))
                    line.addLine(to: CGPoint(x: c.x + u * (r + length), y: c.y + v * (r + length)))
                    ctx.stroke(
                        line, with: .color(.white.opacity(i % 30 == 0 ? 0.92 : i % 5 == 0 ? 0.65 : 0.35)),
                        style: StrokeStyle(lineWidth: i % 30 == 0 ? 1.6 : 1, lineCap: .round))
                }
            }.frame(width: orbit / 0.93, height: orbit / 0.93).allowsHitTesting(false)
            if planning {
                Circle().trim(from: min(fraction, predicted), to: predicted)
                    .stroke(
                        Color.white.opacity(0.76),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [5, 7])
                    )
                    .frame(width: orbit, height: orbit).rotationEffect(.degrees(-90))
                    .animation(animated ? .smooth(duration: 0.26) : nil, value: predicted)
            }
            Circle().trim(from: 0, to: entry || !animated ? fraction : 0)
                .stroke(
                    AngularGradient(
                        colors: [
                            Color(hex: 0xa0fffa), Color(hex: 0x6cfbff), Color(hex: 0x5aaeff),
                            Color(hex: 0xb7abff), Color(hex: 0xbdffff),
                        ], center: .center),
                    style: StrokeStyle(lineWidth: 3.1, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: Color.cyan, radius: 5).shadow(color: Color.cyan.opacity(0.7), radius: 13)
                .frame(width: orbit, height: orbit)
                .animation(animated ? .smooth(duration: 0.5) : nil, value: fraction)
            Circle().fill(.white).frame(width: 7, height: 7).shadow(color: .cyan, radius: 5)
                .offset(y: -orbit / 2).rotationEffect(.degrees(entry || !animated ? 360 * reading.ratio : 0))
                .opacity(reading.ratio > 0 ? 1 : 0)
                .animation(animated ? .smooth(duration: 0.5) : nil, value: reading.ratio)
            if model.active && animated {
                ScanSweep().frame(width: orbit, height: orbit).transition(.opacity)
            }
            if showsReading {
                LensReadout(reading: reading, diameter: diameter)
                    .animation(animated ? .smooth(duration: 0.26) : nil, value: reading)
            }
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(focused && !reduce ? 1.045 : 1)
        .animation(reduce ? nil : .spring(duration: 0.44, bounce: 0.18), value: focused)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.label)
        .accessibilityValue(Format.size(reading.bytes))
        .help("\(reading.label) · \(Format.size(reading.bytes)) of \(Format.size(reading.maximum))")
        .onAppear { withAnimation(animated ? .smooth(duration: 0.84) : nil) { entry = true } }
    }
}

struct LensReadout: View {
    let reading: OceanFocus.Reading
    let diameter: CGFloat
    var body: some View {
        VStack(spacing: diameter * 0.02) {
            HStack(alignment: .firstTextBaseline, spacing: diameter * 0.022) {
                let text = Format.size(reading.bytes)
                let words = text.split(separator: " ")
                Text(words.first.map(String.init) ?? text)
                    .font(.system(size: diameter * 0.181, weight: .light))
                    .tracking(-diameter * 0.007).monospacedDigit().contentTransition(.numericText())
                if let unit = words.last {
                    Text(unit).font(.system(size: diameter * 0.113, weight: .light))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.52).frame(width: diameter * 0.83)
            Text(reading.label).font(.system(size: max(14, diameter * 0.051), weight: .regular))
                .lineLimit(1).truncationMode(.middle).frame(width: diameter * 0.76)
                .contentTransition(.opacity)
        }
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x001438).opacity(0.6), radius: 8, y: 2)
        .offset(y: diameter * 0.049)
    }
}

private struct ScanSweep: View {
    @State private var spin = false
    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                Circle().stroke(Color.cyan.opacity(spin ? 0 : 0.9), lineWidth: 1.5)
                    .scaleEffect(spin ? 1.24 : 0.98)
                    .animation(
                        .easeOut(duration: 1.95).repeatForever(autoreverses: false).delay(Double(i) * 0.9),
                        value: spin)
            }
            Circle().trim(from: 0, to: 0.27)
                .stroke(
                    AngularGradient(
                        colors: [.clear, .cyan, .white], center: .center, startAngle: .zero,
                        endAngle: .degrees(97)), style: StrokeStyle(lineWidth: 4, lineCap: .round)
                )
                .shadow(color: .cyan, radius: 10)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .animation(.linear(duration: 1.25).repeatForever(autoreverses: false), value: spin)
        }.onAppear { spin = true }
    }
}
