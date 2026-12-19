import AppKit
import QuartzCore
import SwiftUI

/// The compositor moves the artwork independently of SwiftUI. There is no
/// per-frame timer or view invalidation while the dashboard is sitting idle.
struct HarborMotion: NSViewRepresentable {
    var night: Bool
    var playing: Bool

    func makeNSView(context: Context) -> HarborLayerView { HarborLayerView() }
    func updateNSView(_ view: HarborLayerView, context: Context) {
        view.update(night: night, playing: playing)
    }
}

final class HarborLayerView: NSView {
    override var isFlipped: Bool { true }
    // Offscreen drawings use model layers. Reuse the animation data at the sample frame time.
    #if GALLERY
    private var samples: [(CALayer, String, Double, Double, Double, Double)] = []
    func renderSampleTime(_ time: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, key, lo, hi, duration, offset) in samples {
            let phase = 0.5 - 0.5 * cos(.pi * (time + offset) / duration)
            layer.setValue(lo + phase * (hi - lo), forKeyPath: key)
        }
        CATransaction.commit()
    }
    #endif

    private let stage = CALayer()
    private var dark: Bool?
    private var playing = false
    private var lastScale: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        stage.anchorPoint = .zero
        stage.bounds = CGRect(x: 0, y: 0, width: 920, height: 254)
        layer?.addSublayer(stage)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let scale = bounds.height / 254
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.position = CGPoint(x: bounds.width * 0.815 - 749 * scale, y: 0)
        stage.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let dark { update(night: dark, playing: playing) }
    }

    func update(night: Bool, playing shouldPlay: Bool) {
        let scale = window?.backingScaleFactor ?? 2
        guard dark != night || playing != shouldPlay || lastScale != scale else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dark = night
        playing = shouldPlay
        lastScale = scale
        #if GALLERY
        samples.removeAll()
        #endif
        stage.sublayers = []
        drawBeacon(night: night)
        drawWater()
        drawBoat()
        drawFlock(night: night)
        CATransaction.commit()
    }

    private func drawBeacon(night: Bool) {
        let beam = CAGradientLayer()
        beam.bounds = CGRect(x: 0, y: 0, width: 320, height: 100)
        beam.anchorPoint = CGPoint(x: 1, y: 0.5)
        beam.position = CGPoint(x: 749, y: 61)
        beam.startPoint = CGPoint(x: 1, y: 0.5)
        beam.endPoint = CGPoint(x: 0, y: 0.5)
        beam.colors = [cg(0xffedab, night ? 0.79 : 0.55), cg(0xffedab, 0)]
        let cone = CAShapeLayer()
        cone.frame = beam.bounds
        cone.path = polygon([(320, 47), (0, 0), (0, 98), (320, 53)])
        beam.mask = cone
        stage.addSublayer(beam)
        glide(beam, "transform.rotation.z", from: -0.12, to: 0.24, duration: 5.3)
        glide(beam, "opacity", from: 0.7, to: 1, duration: 3.4)
        let halo = CAGradientLayer()
        halo.type = .radial
        halo.frame = CGRect(x: 720, y: 32, width: 58, height: 58)
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 0.5)
        halo.colors = [cg(0xfffdf5, 1), cg(0xffde7d, 0.53), cg(0xffde7d, 0)]
        halo.locations = [0, 0.21, 1]
        stage.addSublayer(halo)
        glide(halo, "transform.scale", from: 0.76, to: night ? 1.36 : 1.1, duration: 2.3)
    }

    private func drawWater() {
        for index in 0..<22 {
            let n = Double(index)
            let w = CGFloat(5 + 0.48 * n + 7 * (1 + sin(n * 1.42)))
            let ripple = CAShapeLayer()
            ripple.path = polygon([(-w, 0), (w, 0), (2, 1.45)])
            ripple.position = CGPoint(x: 624 + sin(n * 3.38) * n * 1.15, y: 158 + n * 4.3)
            ripple.fillColor = cg(0xffedab, 0.65)
            stage.addSublayer(ripple)
            let period = 0.85 + (n.truncatingRemainder(dividingBy: 5) * 0.14)
            glide(ripple, "opacity", from: 0.35, to: 1, duration: period, offset: n * 0.4)
            glide(ripple, "transform.scale.x", from: 0.42, to: 1.1, duration: period * 1.1, offset: n * 1.3)
        }
    }

    private func drawBoat() {
        let vessel = CALayer()
        vessel.position = CGPoint(x: 519, y: 193)
        stage.addSublayer(vessel)
        func shape(_ fill: CGColor, _ points: [(Double, Double)]) {
            let piece = CAShapeLayer()
            piece.path = polygon(points)
            piece.fillColor = fill
            piece.contentsScale = lastScale
            vessel.addSublayer(piece)
        }
        shape(cg(0x133757), [(-16, 0), (15, 0), (10, 4), (-12, 4)])
        shape(cg(0xffefcd), [(-1, -3), (-1, -34), (-14, -4)])
        shape(cg(0xff8861), [(1, -3), (1, -30), (12, -4)])
        shape(cg(0xffffff, 0.5), [(-15, 6), (12, 6), (0, 9)])
        glide(vessel, "position.x", from: 498, to: 548, duration: 17, offset: 7)
        glide(vessel, "position.y", from: 191.5, to: 195, duration: 2.1)
        glide(vessel, "transform.rotation.z", from: -0.06, to: 0.049, duration: 2.9)
    }

    private func drawFlock(night: Bool) {
        for index in 0..<5 {
            let n = Double(index)
            let bird = CAShapeLayer()
            let x = 539 + n * 28
            let y = 71 - sin(n * 0.7) * 26
            bird.position = CGPoint(x: x, y: y)
            let w = index == 1 ? 9.0 : 6.0
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -w, y: -1))
            path.addQuadCurve(to: CGPoint(x: 0, y: 2.5), control: CGPoint(x: -2, y: -3))
            path.addQuadCurve(to: CGPoint(x: w, y: -2), control: CGPoint(x: 2, y: -3))
            bird.path = path
            bird.fillColor = nil
            bird.strokeColor = night ? cg(0xffffff, 0.65) : cg(0x1c4462)
            bird.lineWidth = 1.3
            bird.lineCap = .round
            bird.contentsScale = lastScale
            stage.addSublayer(bird)
            glide(bird, "position.x", from: x - 14, to: x + 17, duration: 9 + n * 0.4, offset: 6)
            glide(bird, "position.y", from: y - 3, to: y + 4, duration: 2.8 + n * 0.4, offset: n)
            glide(bird, "transform.scale.y", from: 0.54, to: 1.2, duration: 0.7 + n * 0.17, offset: n)
        }
    }

    private func glide(
        _ layer: CALayer, _ key: String, from: Double, to: Double, duration: Double, offset: Double = 0
    ) {
        #if GALLERY
        samples.append((layer, key, from, to, duration, offset))
        #endif
        guard playing else { return }
        let motion = CABasicAnimation(keyPath: key)
        motion.fromValue = from
        motion.toValue = to
        motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        motion.duration = duration
        motion.timeOffset = offset
        motion.autoreverses = true
        motion.repeatCount = .infinity
        layer.add(motion, forKey: key)
    }

    private func cg(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private func polygon(_ points: [(Double, Double)]) -> CGPath {
        let path = CGMutablePath()
        for (index, point) in points.enumerated() {
            let position = CGPoint(x: point.0, y: point.1)
            if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
        }
        path.closeSubpath()
        return path
    }
}
