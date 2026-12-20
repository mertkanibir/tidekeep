import SwiftUI

/// Local elapsed time is suspended on the last frame. Returning to the
/// window resumes the same swell, even after a long gap in presentation.
struct CoastClock {
    private(set) var elapsed: TimeInterval = 0
    private(set) var since: TimeInterval?
    var running: Bool { since != nil }
    mutating func setPlaying(_ play: Bool, at now: TimeInterval) {
        guard play != running else { return }
        elapsed = time(at: now)
        since = play ? now : nil
    }
    func time(at now: TimeInterval) -> TimeInterval {
        guard let since else { return elapsed }
        return elapsed + max(0, now - since)
    }
}

/// Every path is defined in CoastArt. Canvas composites the curves directly
/// at the display scale, including continuously during live window resizing.
struct CoastCanvas: View, Animatable {
    nonisolated var reveal: CGFloat = 0
    var split: CGFloat = 0.42
    var seconds: TimeInterval = 0
    let night: Bool
    var banner: Bool = false
    nonisolated var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }
    var body: some View {
        Canvas(opaque: true, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
            let drawing = CoastArt(
                size: size, seconds: seconds, reveal: reveal, split: split, night: night, banner: banner)
            context.scaleBy(x: size.width / CoastArt.bounds.width, y: size.height / CoastArt.bounds.height)
            drawing.trace { mark in
                let path = Path(mark.path)
                context.opacity = mark.alpha
                if let fill = mark.fill { context.fill(path, with: .color(Color(hex: fill))) }
                if let line = mark.line {
                    context.stroke(
                        path, with: .color(Color(hex: line)),
                        style: StrokeStyle(lineWidth: mark.width, lineCap: .round, lineJoin: .round))
                }
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct OceanScene: View {
    let layout: StageLayout
    @AppStorage("animateWater") private var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var clock = CoastClock()
    @State private var visible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let playing = animate && !reduce && !lowPower && visible && phase == .active
        let night = scheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !clock.running)) { _ in
            CoastCanvas(
                reveal: layout.open ? 1 : 0, split: layout.left / max(1, layout.size.width),
                seconds: clock.time(at: ProcessInfo.processInfo.systemUptime), night: night
            )
            .id(night)
            .transition(.opacity)
            .animation(reduce ? nil : .smooth(duration: 0.52), value: night)
        }
        .onChange(of: playing, initial: true) { _, active in
            #if !GALLERY
            clock.setPlaying(active, at: ProcessInfo.processInfo.systemUptime)
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) {
            note in
            if let owner = note.object as? NSWindow, owner.identifier?.rawValue == "main" {
                visible = owner.occlusionState.contains(.visible)
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// A still composition for appearance previews, About and the installer.
struct WaterPlate: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { CoastCanvas(night: scheme == .dark) }
}

struct Harbor: View {
    var body: some View {
        ZStack {
            WaterPlate()
            LinearGradient(
                colors: [Color(hex: 0x241149).opacity(0.66), .clear], startPoint: .leading, endPoint: .trailing)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct OceanGlass: View {
    var layout: StageLayout? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Group {
            if opaque || contrast == .increased {
                Color.card
            } else {
                LinearGradient(
                    colors: scheme == .dark
                        ? [Color(hex: 0x292341), Color(hex: 0x211c3a), Color(hex: 0x241e42)]
                        : [Color(hex: 0xfffbf7), Color(hex: 0xfffaf7), Color(hex: 0xf7f3ff)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .opacity(layout == nil ? 1 : 0.997)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A single brush silhouette small enough to use beside the wordmark.
struct CrestMark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 22))
        p.addCurve(to: CGPoint(x: 25, y: 4.5), control1: CGPoint(x: 5, y: 17), control2: CGPoint(x: 9, y: -4))
        p.addCurve(to: CGPoint(x: 27, y: 11.5), control1: CGPoint(x: 30, y: 7), control2: CGPoint(x: 29, y: 13))
        p.addCurve(to: CGPoint(x: 15, y: 10.8), control1: CGPoint(x: 22, y: 5), control2: CGPoint(x: 18, y: 7))
        p.addCurve(
            to: CGPoint(x: 31, y: 20.5), control1: CGPoint(x: 10, y: 18), control2: CGPoint(x: 24, y: 21))
        p.addCurve(to: CGPoint(x: 1, y: 23), control1: CGPoint(x: 23, y: 25), control2: CGPoint(x: 6, y: 24))
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: rect.width / 31, y: rect.height / 24))
    }
}
