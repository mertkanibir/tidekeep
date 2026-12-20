import AppKit
import QuartzCore
import SwiftUI

/// SwiftUI drives the short camera movement. Once the scene settles, Core
/// Animation interpolates the individual vector paths at display cadence.
/// There is no application-side timer while the water moves.
struct CoastCompositor: View, Animatable {
    nonisolated var reveal: CGFloat
    let split: CGFloat
    let size: CGSize
    let night: Bool
    let playing: Bool
    nonisolated var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }
    var body: some View {
        CoastBridge(
            camera: CoastCamera(size: size, split: split, reveal: max(0, min(1, reveal)), night: night),
            playing: playing)
    }
}

struct CoastCamera: Equatable, Sendable {
    let size: CGSize
    let split: CGFloat
    let reveal: CGFloat
    let night: Bool
    var settled: Bool { reveal == 0 || reveal == 1 }

    func frame(at seconds: TimeInterval) -> [CoastArt.Mark] {
        var marks: [CoastArt.Mark] = []
        marks.reserveCapacity(104)
        CoastArt(size: size, seconds: seconds, reveal: reveal, split: split, night: night).trace {
            marks.append($0)
        }
        return marks
    }

    /// The last water ridge reaches the original position of the next one
    /// just before wrap. Sampling the exact reset here would reverse the sea.
    func keyframes() -> [[CoastArt.Mark]] {
        let count = Int(CoastArt.period * 8)
        let end = CoastArt.period.nextDown
        return (0...count).map { index in
            frame(at: min(end, Double(index) / 8))
        }
    }
}

private struct CoastBridge: NSViewRepresentable {
    let camera: CoastCamera
    let playing: Bool
    func makeNSView(context: Context) -> CoastLayerView { CoastLayerView() }
    func updateNSView(_ view: CoastLayerView, context: Context) {
        view.present(camera, playing: playing)
    }
    static func dismantleNSView(_ nsView: CoastLayerView, coordinator: ()) {
        nsView.reset()
    }
}

final class CoastLayerView: NSView {
    private let scene = CALayer()
    private var strokes: [CAShapeLayer] = []
    private var camera: CoastCamera?
    private var clock = CoastClock()
    private var generation: Task<Void, Never>?
    private(set) var installed = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        scene.anchorPoint = .zero
        scene.bounds = CGRect(origin: .zero, size: CoastArt.bounds)
        layer?.addSublayer(scene)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // AppKit's native view coordinates are y-up. Artists work y-down.
        scene.position = CGPoint(x: 0, y: bounds.height)
        scene.setAffineTransform(
            CGAffineTransform(
                scaleX: bounds.width / CoastArt.bounds.width,
                y: -bounds.height / CoastArt.bounds.height))
        CATransaction.commit()
    }

    func reset() {
        generation?.cancel()
        generation = nil
        installed = false
        for shape in strokes { shape.removeAllAnimations() }
    }

    func present(_ next: CoastCamera, playing: Bool) {
        guard camera != next || clock.running != playing else { return }
        let now = CACurrentMediaTime()
        clock.setPlaying(playing, at: now)
        camera = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reset()
        apply(next.frame(at: clock.time(at: now)))
        CATransaction.commit()
        if playing && next.settled && !inLiveResize { start(next) }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if let camera, clock.running, camera.settled, !installed { start(camera) }
    }

    private func apply(_ marks: [CoastArt.Mark]) {
        if marks.count != strokes.count {
            strokes.forEach { $0.removeFromSuperlayer() }
            strokes = marks.map { _ in
                let layer = CAShapeLayer()
                layer.anchorPoint = .zero
                layer.lineCap = .round
                layer.lineJoin = .round
                layer.contentsScale = window?.backingScaleFactor ?? 2
                scene.addSublayer(layer)
                return layer
            }
        }
        for (mark, shape) in zip(marks, strokes) {
            shape.path = mark.path
            shape.fillColor = mark.fill.map(Self.color)
            shape.strokeColor = mark.line.map(Self.color)
            shape.lineWidth = mark.width
            shape.opacity = Float(mark.alpha)
        }
    }
    private static func color(_ rgb: UInt32) -> CGColor {
        CGColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private func start(_ key: CoastCamera) {
        generation?.cancel()
        generation = Task { [weak self] in
            let samples = await Task.detached(priority: .utility) { key.keyframes() }.value
            guard !Task.isCancelled, let self, self.camera == key, self.clock.running else { return }
            self.install(samples)
        }
    }

    private func install(_ poses: [[CoastArt.Mark]]) {
        guard let first = poses.first, poses.allSatisfy({ $0.count == strokes.count }) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let now = CACurrentMediaTime()
        let offset = clock.time(at: now).truncatingRemainder(dividingBy: CoastArt.period)
        let start = scene.convertTime(now, from: nil) - offset
        func play(_ property: String, _ values: [Any], on layer: CAShapeLayer) {
            let animation = CAKeyframeAnimation(keyPath: property)
            animation.duration = CoastArt.period
            animation.values = values
            animation.calculationMode = .linear
            // An offscreen transaction can evict unmanaged animations before
            // the view is attached. reset() owns all suspension and teardown.
            animation.isRemovedOnCompletion = false
            animation.repeatCount = .infinity
            animation.beginTime = start
            layer.add(animation, forKey: property)
        }
        for i in strokes.indices {
            if poses.contains(where: { $0[i].path != first[i].path }) {
                play("path", poses.map { $0[i].path }, on: strokes[i])
            }
            if poses.contains(where: { $0[i].alpha != first[i].alpha }) {
                play("opacity", poses.map { NSNumber(value: Float($0[i].alpha)) }, on: strokes[i])
            }
        }
        CATransaction.commit()
        installed = true
    }
}
