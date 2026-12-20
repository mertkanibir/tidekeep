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

/// The scale sits in the open curl of the wave. The text, bar and plan marker
/// share one measurement, including during keyboard previews.
struct WaveGauge: View {
    let model: Workspace
    let diameter: CGFloat
    let focused: Bool
    var showsReading = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("animateWater") private var animate = true
    @State private var entered = false
    var body: some View {
        let reading = model.focus.value(for: model)
        let planning =
            model.page == .planner && model.focus.planGoal != nil && model.focus.quickMatch == nil
            && !model.active && model.panel?.placement != .detail
        let maximum = Double(max(1, reading.maximum))
        let selected = planning ? min(1, Double(model.selectedBytes) / maximum) : reading.ratio
        let proposed = planning ? min(1, Double(model.focus.projected) / maximum) : 0
        let visible = entered || reduce
        ZStack {
            if showsReading {
                WaveReading(reading: reading, diameter: diameter)
                    .animation(reduce ? nil : .smooth(duration: 0.32), value: reading)
            }
            TideMeter(
                amount: visible ? selected : 0, suggested: visible ? proposed : 0,
                target: planning ? reading.ratio : nil,
                busy: model.active && !reduce && animate
            )
            .frame(width: diameter * 0.714, height: diameter * 0.043)
            .offset(y: diameter * 0.216)
            .animation(reduce ? nil : .smooth(duration: 0.4), value: reading)
            .animation(reduce ? nil : .smooth(duration: 0.32), value: selected)
            .animation(reduce ? nil : .smooth(duration: 0.32), value: proposed)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(focused && !reduce ? 1.045 : 1)
        .animation(reduce ? nil : .spring(duration: 0.43, bounce: 0.12), value: focused)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.label)
        .accessibilityValue(Format.size(reading.bytes))
        .help("\(reading.label) · \(Format.size(reading.bytes)) of \(Format.size(reading.maximum))")
        .onAppear { withAnimation(reduce ? nil : .smooth(duration: 0.75)) { entered = true } }
    }
}

private struct TideMeter: View {
    let amount: CGFloat
    let suggested: CGFloat
    let target: CGFloat?
    let busy: Bool
    @State private var slide = false
    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            let mid = area.size.height * 0.5
            let progress = amount * width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 7.5)
                if suggested > 0 {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: mid))
                        p.addLine(to: CGPoint(x: width * suggested, y: mid))
                    }
                    .stroke(
                        Color(hex: 0xffd6ac), style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [4, 8])
                    )
                    .frame(width: width, height: area.size.height)
                }
                Capsule().fill(Color(hex: 0xffc397)).frame(width: max(0, progress), height: 7.5)
                if busy {
                    Capsule().fill(.white).frame(width: width * 0.22, height: 7.5)
                        .offset(x: slide ? width * 0.78 : 0)
                        .onAppear { slide = true }
                        .onDisappear { slide = false }
                        .animation(.easeInOut(duration: 0.92).repeatForever(autoreverses: true), value: slide)
                }
                let dot = target ?? amount
                if dot > 0 {
                    Circle().fill(Color(hex: 0xfff7e9))
                        .overlay(Circle().stroke(Color(hex: 0x5942bc), lineWidth: 1.2))
                        .frame(width: 14, height: 14).offset(x: width * dot - 7)
                }
            }.frame(width: width, height: area.size.height, alignment: .leading)
        }
    }
}

struct WaveReading: View {
    let reading: OceanFocus.Reading
    let diameter: CGFloat
    var body: some View {
        let words = Format.size(reading.bytes).split(separator: " ")
        ZStack {
            HStack(alignment: .firstTextBaseline, spacing: diameter * 0.018) {
                Text(words.first.map(String.init) ?? "")
                    .font(.system(size: diameter * 0.225, weight: .semibold, design: .rounded))
                    .tracking(-diameter * 0.011)
                    .monospacedDigit().contentTransition(.numericText(value: Double(reading.bytes)))
                if let unit = words.last {
                    Text(unit).font(.system(size: diameter * 0.114, weight: .medium, design: .rounded))
                        .tracking(-diameter * 0.003)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.54)
            .frame(width: diameter * 0.91)
            .offset(y: -diameter * 0.012)
            Text(reading.label)
                .font(.system(size: diameter * 0.055, weight: .medium, design: .rounded))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: diameter * 0.87)
                .offset(y: diameter * 0.133)
                .contentTransition(.opacity)
        }
        .foregroundStyle(Color(hex: 0xfffbf6))
        .shadow(color: Color(hex: 0x321678).opacity(0.15), radius: 2, y: 2)
    }
}
