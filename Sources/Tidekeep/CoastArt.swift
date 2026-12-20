import CoreGraphics
import Foundation

/// Vector artwork in a 1244 × 700 design space. The live Canvas and the
/// offline tour use the same outlines, color tables and clock. There is no
/// bitmap behind the artwork. Coordinate origin is the upper left.
struct CoastArt {
    static let period: Double = 24
    static let bounds = CGSize(width: 1244, height: 700)
    let size: CGSize
    let seconds: Double
    let reveal: CGFloat
    let split: CGFloat
    let night: Bool
    let banner: Bool

    init(
        size: CGSize, seconds: Double = 0, reveal: CGFloat = 0, split: CGFloat = 0.42, night: Bool = false,
        banner: Bool = false
    ) {
        self.size = size
        self.seconds = seconds
        self.reveal = max(0, min(1, reveal))
        self.split = split * Self.bounds.width
        self.night = night
        self.banner = banner
    }

    /// CGPath has mutable subclasses. Only immutable copies leave the
    /// drawing function for the compositor's off-main sampling pass.
    struct Mark: @unchecked Sendable {
        let path: CGPath
        let fill: UInt32?
        let line: UInt32?
        let width: CGFloat
        let alpha: CGFloat
    }
    private var phase: CGFloat { seconds.truncatingRemainder(dividingBy: Self.period) * 2 * .pi / Self.period }
    private var ratio: CGFloat { max(1, size.height) * 1244 / (max(1, size.width) * 700) }
    private var aspect: CGFloat { min(1.5, max(0.56, ratio)) }
    // Independent x and y compensation keeps disks circular through a
    // portrait resize and prevents distant trees from crowding each other.
    private var vertical: CGFloat { aspect / ratio }
    private var pen: UInt32 { night ? 0x201541 : 0x38285e }
    private func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * reveal }
    private func shade(_ day: UInt32, _ evening: UInt32) -> UInt32 { night ? evening : day }
    private func brush(
        _ emit: (Mark) -> Void, _ path: CGPath, _ fill: UInt32?, _ line: UInt32? = nil,
        _ width: CGFloat = 1, _ alpha: CGFloat = 1, transform: CGAffineTransform = .identity
    ) {
        var tr = transform
        guard let shape = transform.isIdentity ? path.copy() : path.copy(using: &tr) else { return }
        emit(Mark(path: shape, fill: fill, line: line, width: width, alpha: alpha))
    }

    func trace(_ emit: (Mark) -> Void) {
        sky(emit)
        shore(emit)
        swell(emit)
        breaker(emit)
    }

    /// A deterministic render for proofs and movies. The destination is y-down.
    func draw(in context: CGContext) {
        context.saveGState()
        context.scaleBy(x: size.width / 1244, y: size.height / 700)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        func color(_ value: UInt32) -> CGColor {
            CGColor(
                srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
        }
        trace { mark in
            context.setAlpha(mark.alpha)
            context.addPath(mark.path)
            if let fill = mark.fill { context.setFillColor(color(fill)) }
            if let line = mark.line {
                context.setLineWidth(mark.width)
                context.setStrokeColor(color(line))
            }
            context.drawPath(using: mark.fill == nil ? .stroke : mark.line == nil ? .fill : .fillStroke)
        }
        context.restoreGState()
    }
}

extension CGMutablePath {
    fileprivate func move(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
    fileprivate func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
    fileprivate func arc(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat)
    {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
    }
    fileprivate func quad(_ ax: CGFloat, _ ay: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: ax, y: ay))
    }
    fileprivate func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
        addEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }
}

extension CoastArt {
    fileprivate func sky(_ emit: (Mark) -> Void) {
        let t = phase
        let sky = shade(0xf6c9eb, 0x514183)
        brush(emit, CGPath(rect: CGRect(x: -2, y: -2, width: 1248, height: 706), transform: nil), sky)
        // Uneven, warm strata of color echo the hand-painted horizon.
        let bank = CGMutablePath()
        bank.move(-5, 181)
        bank.arc(276, 167, 936, 173, 1250, 134)
        bank.line(1250, 415)
        bank.line(-5, 415)
        bank.closeSubpath()
        brush(emit, bank, shade(0xffd8df, 0xaf70a6), nil, 1, night ? 0.65 : 0.47)
        let glow = CGMutablePath()
        glow.move(-5, 238)
        glow.quad(702, 265, 1250, 183)
        glow.line(1250, 403)
        glow.line(-5, 403)
        glow.closeSubpath()
        brush(emit, glow, shade(0xffddcc, 0xe28fae), nil, 1, night ? 0.55 : 0.32)
        let haze = CGMutablePath()
        for i in (banner ? 4 : 0)..<7 {
            let n = CGFloat(i)
            let x = 50 + n * 192 + 22 * sin(t + n * 2)
            let y = 83 + CGFloat((i * 37) % 113)
            haze.move(x - 180, y + 9)
            haze.quad(x + 120, y - 7, x + 250, y - 5)
            haze.quad(x + 198, y + 3, x - 180, y + 9)
        }
        brush(emit, haze, shade(0xffefee, 0xfac6dc), nil, 1, night ? 0.14 : 0.40)

        if night {
            for i in 0..<4 {
                let stars = CGMutablePath()
                for k in 0..<15 {
                    let x = CGFloat((k * 119 + i * 281) % 1244)
                    let y = CGFloat(9 + (k * 79 + i * 33) % 190)
                    if k % 7 == 0 {
                        let r = 3.3 + sin(t * 5 + CGFloat(i))
                        stars.move(x, y - r * 1.5)
                        stars.quad(x, y, x + r, y)
                        stars.quad(x, y, x, y + 1.5 * r)
                        stars.quad(x, y, x - r, y)
                        stars.quad(x, y, x, y - 1.5 * r)
                    } else {
                        let r = CGFloat(k % 3) * 0.43 + 0.74
                        stars.oval(x, y, r * aspect, r * vertical)
                    }
                }
                brush(emit, stars, 0xfff6da, nil, 1, 0.67 + 0.26 * sin(t * 4 + CGFloat(i) * 2.2))
            }
        }
        let sunX = mix(899, split * 0.561)
        let sunY = mix(94, 92)
        let disk = CGMutablePath()
        let radius = mix(25, 21)
        disk.oval(sunX, sunY, radius * aspect, radius * vertical)
        brush(emit, disk, night ? 0xffe8b8 : 0xfffdf6)
        if night {
            let craters = CGMutablePath()
            craters.oval(sunX + 7 * aspect, sunY + 8 * vertical, 4 * aspect, 4 * vertical)
            craters.oval(sunX + 11 * aspect, sunY, 2.5 * aspect, 2.5 * vertical)
            brush(emit, craters, 0xf7ca8f, nil, 1, 0.46)
        }
        let clouds: [(CGFloat, CGFloat, CGFloat)] = [
            (14, 122, 0.82), (360, 48, 0.56), (660, 46, 0.98), (813, 149, 0.50), (980, 93, 0.85),
            (1205, 130, 0.58), (128, 89, 0.66),
        ]
        for (i, cloud) in clouds.enumerated() {
            if banner && cloud.0 < 560 { continue }
            let x = cloud.0 + 32 * sin(t + CGFloat(i) * 1.34) - reveal * CGFloat((i + 1) % 3) * 62
            let y = cloud.1 + 1.7 * sin(t * 3 + CGFloat(i))
            let s = cloud.2
            let form = CGMutablePath()
            form.move(0, 0)
            form.quad(7, -5, 21, -4)
            form.arc(27, -11, 34, -10, 41, -7)
            form.quad(46, -17, 58, -14)
            form.arc(63, -26, 83, -24, 88, -12)
            form.quad(100, -18, 109, -6)
            form.quad(121, -10, 124, -4)
            form.quad(140, -5, 146, 0)
            form.quad(76, 1.8, 0, 0)
            brush(
                emit, form, shade(0xfffdfb, 0xd4a7d8), nil, 1, night ? 0.47 : 0.94,
                transform: CGAffineTransform(translationX: x, y: y).scaledBy(
                    x: s * aspect, y: s * min(1, vertical)))
        }
        // Shallow wingbeats and a slowly drifting flock. The two halves of
        // each silhouette hinge at a shared body instead of moving as a tile.
        let gulls: [(CGFloat, CGFloat, CGFloat)] = [
            (82, 130, 0.75), (113, 158, 0.57), (720, 133, 1.02), (772, 157, 0.8), (882, 177, 0.72),
            (929, 164, 0.50),
        ]
        for (i, bird) in gulls.enumerated() {
            if banner && bird.0 < 560 { continue }
            let n = CGFloat(i)
            let x = bird.0 + 51 * sin(t + n * 0.43) - reveal * (i > 1 ? 618 : 32)
            let y = bird.1 + 8 * cos(t * 2 + n) - reveal * (i > 1 ? 40 : 15)
            let height = 5.8 + sin(t * 16 + n * 1.34) * 4.8
            let wings = CGMutablePath()
            wings.move(-19, -height)
            wings.quad(-10, -height - 3, 0, 1)
            wings.quad(8, -height - 3, 19, -height + 0.5)
            brush(
                emit, wings, nil, shade(0x49366b, 0xffdeed), 1.5, 0.90,
                transform: CGAffineTransform(translationX: x, y: y).scaledBy(
                    x: bird.2 * aspect, y: bird.2 * min(1, vertical)))
        }
    }

    fileprivate func shore(_ emit: (Mark) -> Void) {
        let shift = mix(0, split * 0.73 - 968)
        let tr = CGAffineTransform(translationX: shift, y: banner ? 74 : 0).scaledBy(x: 1, y: banner ? 0.82 : 1)
        let ink = shade(0x774963, 0x382858)
        let hills = CGMutablePath()
        hills.move(-70, 177)
        hills.quad(-10, 118, 36, 111)
        hills.arc(85, 121, 160, 250, 276, 226)
        hills.line(475, 198)
        hills.quad(616, 223, 711, 167)
        hills.arc(739, 147, 740, 142, 757, 151)
        hills.arc(839, 195, 837, 252, 900, 219)
        hills.quad(957, 191, 992, 222)
        hills.quad(1024, 250, 1059, 232)
        hills.quad(1093, 213, 1117, 238)
        hills.quad(1173, 299, 1264, 159)
        hills.line(2010, 191)
        hills.line(2010, 408)
        hills.line(-70, 408)
        hills.closeSubpath()
        brush(emit, hills, shade(0xf2c49f, 0xba7890), ink, 0.9, transform: tr)
        let sunny = CGMutablePath()
        sunny.move(762, 155)
        sunny.arc(831, 199, 842, 265, 924, 226)
        sunny.arc(970, 199, 979, 261, 1050, 241)
        sunny.arc(973, 297, 894, 267, 869, 286)
        sunny.quad(820, 306, 780, 293)
        sunny.quad(847, 260, 762, 155)
        sunny.move(1080, 300)
        sunny.quad(1212, 280, 1260, 170)
        sunny.line(1285, 320)
        sunny.closeSubpath()
        brush(emit, sunny, shade(0xfba875, 0xd98087), nil, 1, 0.58, transform: tr)
        let distant = CGMutablePath()
        distant.move(-70, 377)
        distant.line(605, 352)
        distant.arc(670, 375, 681, 317, 702, 343)
        distant.quad(727, 366, 747, 352)
        distant.line(812, 355)
        distant.arc(859, 352, 836, 324, 880, 336)
        distant.arc(918, 352, 931, 329, 952, 366)
        distant.line(1118, 365)
        distant.line(1350, 410)
        distant.line(-70, 412)
        distant.closeSubpath()
        brush(emit, distant, shade(0xf2ac77, 0xa8617d), ink, 0.8, transform: tr)
        let line = CGMutablePath()
        line.move(744, 149)
        line.quad(776, 182, 742, 175)
        line.quad(728, 171, 765, 200)
        line.move(31, 112)
        line.quad(56, 128, 15, 131)
        line.quad(-4, 135, 24, 152)
        line.line(-5, 156)
        line.move(904, 222)
        line.quad(942, 210, 936, 237)
        line.move(566, 367)
        line.line(1012, 365)
        brush(emit, line, nil, ink, 0.9, 0.74, transform: tr)
        let coast = CGMutablePath()
        coast.move(-30, 399)
        coast.line(664, 399)
        coast.arc(761, 414, 782, 377, 844, 393)
        coast.arc(908, 368, 933, 385, 965, 358)
        coast.quad(989, 337, 1041, 348)
        coast.arc(1080, 335, 1104, 346, 1146, 318)
        coast.arc(1190, 300, 1235, 313, 1319, 270)
        coast.line(2050, 310)
        coast.line(2050, 437)
        coast.line(-30, 436)
        coast.closeSubpath()
        brush(emit, coast, shade(0xffd4b6, 0xde94a1), ink, 1.0, transform: tr)
        let details = CGMutablePath()
        details.move(858, 397)
        details.quad(921, 386, 982, 371)
        details.move(1029, 385)
        details.quad(1068, 361, 1096, 375)
        details.move(1090, 350)
        details.quad(1124, 333, 1156, 332)
        details.move(1147, 395)
        details.quad(1173, 388, 1235, 387)
        brush(emit, details, nil, ink, 0.85, 0.86, transform: tr)
        // Track the beach as one plane. A closer palm must not slide
        // through either of its neighbors when a folder opens.
        let nearTree = mix(1214, split * 0.99)
        let spacing = mix(1, min(1, split * 0.74 / 408))
        palm(emit, x: nearTree - 408 * spacing, y: 391, height: 151 * spacing, lean: 29 * spacing, id: 1)
        palm(emit, x: nearTree - 249 * spacing, y: 365, height: 115 * spacing, lean: -16 * spacing, id: 2)
        palm(emit, x: nearTree, y: 345, height: mix(213, 170), lean: mix(-80, -46), id: 0)
    }
}

extension CoastArt {
    /// A bent trunk has a fixed root. Each frond flexes about the moving crown,
    /// with the tip lagging the central rib by a fraction of the gust.
    fileprivate func palm(
        _ emit: (Mark) -> Void, x: CGFloat, y: CGFloat, height: CGFloat, lean: CGFloat, id: CGFloat
    ) {
        let t = phase
        let s = height / 210
        let wind = sin(3 * t + id) * 0.07 + sin(7 * t + id * 1.47) * 0.025
        let dx = lean + wind * 47 * s
        let topY = y - height
        let root: CGFloat = min(id == 0 ? 16 : 7, height * 0.10)
        let width: CGFloat = min(id == 0 ? 11 : 5, height * 0.063)
        let ink = shade(0x4a2b57, 0x221a43)
        func trunkPoint(_ level: CGFloat, _ side: CGFloat) -> CGPoint {
            let radius = width * (1 - level * 0.78)
            let bend = dx * level * (0.55 + level * 0.45)
            return CGPoint(x: x + (bend + side * radius) * aspect, y: y - height * level)
        }
        let trunk = CGMutablePath()
        trunk.move(to: trunkPoint(0, -1))
        for k in 1...12 { trunk.addLine(to: trunkPoint(CGFloat(k) / 12, -1)) }
        for k in (0...12).reversed() { trunk.addLine(to: trunkPoint(CGFloat(k) / 12, 1)) }
        trunk.closeSubpath()
        brush(emit, trunk, shade(0xac5a77, 0x703e69), ink, 1.0)
        let edge = CGMutablePath()
        edge.move(to: trunkPoint(0, 0.38))
        for k in 1...12 { edge.addLine(to: trunkPoint(CGFloat(k) / 12, 0.38)) }
        for k in (0...12).reversed() { edge.addLine(to: trunkPoint(CGFloat(k) / 12, 1)) }
        edge.closeSubpath()
        brush(emit, edge, shade(0xf6958c, 0xc7708c))
        let marks = CGMutablePath()
        for k in 1...9 {
            let ratio = CGFloat(k) / 10
            let mid = trunkPoint(ratio, 0)
            marks.move(to: trunkPoint(ratio, -1))
            marks.addQuadCurve(to: trunkPoint(ratio, 1), control: CGPoint(x: mid.x, y: mid.y + 4 * s))
        }
        marks.move(x - root, y + 3)
        marks.quad(x - root * 0.55, y - 3, x + 1, y)
        marks.quad(x + root * 0.59, y + 1, x + 2 * root, y - 2)
        brush(emit, marks, nil, ink, 0.93, 0.90)
        let crown = trunkPoint(1, 0)
        let leaves: [(CGFloat, CGFloat, CGFloat)] = [
            (-154, 52, 61), (-86, -151, 19), (126, -121, 12), (147, 83, 57),
            (53, 139, 46), (-77, 153, 52), (-107, -96, 18),
        ]
        for (index, spec) in leaves.enumerated() {
            let j = CGFloat(index)
            let adjustment = id == 0 ? min(1, 1.34 / aspect) : min(1, 1.18 / aspect)
            let arm = adjustment * s * (id == 0 ? 0.89 : 0.68) * (1 + 0.08 * sin(id * 7 + j * 12))
            let sway = wind + 0.031 * sin(t * 5 + j * 1.6 + id)
            let dx = spec.0 * arm
            let dy = spec.1 * arm + sin(t * 4 + j + id) * 3.5 * s
            let length = hypot(dx, dy)
            let sign: CGFloat = dx < 0 ? -1 : 1
            let bend = spec.2 * arm * 0.81 * (1 + sway)
            let scale = (16.2 + sin(j * 7) * 2.3) * arm
            let lean = sway + sin(3 * t + id + j) * 0.031
            let tr = CGAffineTransform(translationX: crown.x, y: topY)
                .scaledBy(x: aspect, y: min(1, vertical))
                .rotated(by: atan2(dy, dx) + lean)
                .scaledBy(x: 1, y: sign)
            func p(_ u: CGFloat, _ width: CGFloat) -> CGPoint {
                let center = -4 * bend * u * (1 - u)
                let span = scale * pow(max(0, sin(.pi * u)), 0.58)
                let flutter = sway * 9 * arm * u * u
                return CGPoint(x: u * length, y: center + span * width + flutter)
            }
            let leaf = CGMutablePath()
            leaf.move(0, 0)
            leaf.addCurve(
                to: p(1, 0), control1: CGPoint(x: length * 0.26, y: -bend * 1.32 - scale * 1.14),
                control2: CGPoint(x: length * 0.70, y: -bend * 1.38 - scale * 1.21))
            for (u, w) in [
                (0.84, 1.0), (0.86, 0.35), (0.682, 1.1), (0.69, 0.71),
                (0.51, 1.0), (0.528, 0.38), (0.34, 1.06), (0.35, 0.69), (0.17, 0.72), (0, 0.0),
            ] {
                leaf.addLine(to: p(u, w))
            }
            leaf.closeSubpath()
            let shadeLeaf = index % 2 == 0 ? shade(0x3c5488, 0x302961) : shade(0x475e92, 0x393070)
            brush(emit, leaf, shadeLeaf, shade(0x24285d, 0x181538), 1.03, transform: tr)
            let rib = CGMutablePath()
            rib.move(0, 0)
            rib.addCurve(
                to: p(0.955, 0), control1: CGPoint(x: length * 0.27, y: -bend * 1.3 - scale * 0.44),
                control2: CGPoint(x: length * 0.67, y: -bend * 1.33 - scale * 0.35))
            for k in 0...8 { rib.addLine(to: p(0.90 - 0.109 * CGFloat(k), -0.13)) }
            rib.closeSubpath()
            brush(emit, rib, shade(0x6984aa, 0x665491), nil, 1, 0.75, transform: tr)
        }
    }

    /// Distinct bands travel at increasing speeds toward the foreground.
    fileprivate func swell(_ emit: (Mark) -> Void) {
        let t = phase
        let ink = shade(0x41317d, 0x271956)
        let waves: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (401, 69, 2, 4), (432, 78, 3, 9), (478, 94, 4, 13), (542, 103, 5, 11), (601, 119, 6, 9),
        ]
        let water: [UInt32] =
            night
            ? [0x7362c3, 0x5948ac, 0x6253b8, 0x51409c, 0x5341a7]
            : [0x7564f1, 0x7056ed, 0x8066f3, 0x7158ee, 0x6852dd]
        let foam = shade(0xb1acff, 0x9e99ed)
        let start = max(0, mix(552, split * 0.54) - 120)
        for (i, row) in waves.enumerated() {
            let j = CGFloat(i)
            let length = row.1
            let level = row.0 + sin(t * 4 + j) * 2.7
            // Keep every point moving forward across the complete animation.
            // Extra crests enter behind the foreground wave. Their number
            // remains fixed so Core Animation always pairs the same handles.
            let travel = t / (2 * .pi) * row.2
            let offset = (j * 0.3).truncatingRemainder(dividingBy: 1)
            let x0 = start + (travel + offset - row.2 - 2) * length
            let count = Int(ceil((1260 - start) / length)) + Int(row.2) + 3
            let edge = CGMutablePath()
            let froth = CGMutablePath()
            func peak(_ index: Int) -> CGPoint {
                let x = x0 + length * CGFloat(index)
                let sway = sin(x * 0.024 + t * 4 + j)
                return CGPoint(x: x + length * 0.115 * sway, y: level - 5.0 + 2.6 * sin(x * 0.032 + t * 2 + j))
            }
            for k in 0...count {
                let a = peak(k)
                let b = peak(k + 1)
                let x = a.x
                let y = a.y
                let span = b.x - a.x
                let depth = 8 + sin(x * 0.019 + t * 3 + j) * 2.9
                if k == 0 { edge.move(to: a) }
                froth.move(to: a)
                for p in [edge, froth] {
                    p.arc(x + span * 0.20, y + depth, x + span * 0.68, b.y + depth - 2, b.x, b.y)
                }
                let drop = row.3 + 5.5 * sin(t * 7 + x * 0.035 + j * 2)
                froth.quad(x + span * 0.90, b.y + drop * 0.65, x + span * 0.76, y + depth + 2)
                froth.arc(
                    x + span * 0.63, y + depth + 2, x + span * 0.56, y + drop + 11, x + span * 0.48,
                    y + drop + 9)
                froth.arc(
                    x + span * 0.41, y + drop + 6, x + span * 0.72, y + depth, x + span * 0.50, y + depth + 2)
                froth.quad(x + span * 0.14, y + depth + 4, x, y)
            }
            edge.line(1500, 725)
            edge.line(start - 3 * length, 725)
            edge.closeSubpath()
            brush(emit, edge, water[i], ink, 1.1)
            brush(emit, froth, foam)
        }
    }
}

extension CoastArt {
    /// The front wave owns the readout's clear space. During expansion the
    /// crest rolls down and to the left, exposing the palms behind the curl.
    fileprivate func breaker(_ emit: (Mark) -> Void) {
        let t = phase
        let sx = mix(1.01, split * 0.947 / 785)
        let origin: CGFloat = banner ? 149 : mix(42, 97)
        let sy = (700 - origin) / 700
        let right = 1270 / sx
        let tr = CGAffineTransform(translationX: 0, y: origin).scaledBy(x: sx, y: sy)
        let line = shade(0x3b2b87, 0x20154f)
        let base = shade(0x5d46d4, 0x4432a4)
        let deep = shade(0x5039bf, 0x352686)
        let upper = shade(0x7057f3, 0x6b52e0)
        let rim = shade(0xb2a7ff, 0xb0a7ff)
        let lift = sin(4 * t) * 7 + sin(7 * t + 1.2) * 2.4
        let roll = cos(4 * t) * 10 + sin(3 * t + 2) * 3
        func lobe(_ index: CGFloat) -> CGFloat { sin(5 * t + index * 1.13) * 7 + cos(7 * t + index * 0.73) * 4 }
        func path(
            _ f: UInt32?, _ edge: UInt32? = nil, _ width: CGFloat = 1, _ alpha: CGFloat = 1,
            _ body: (CGMutablePath) -> Void
        ) {
            let p = CGMutablePath()
            body(p)
            brush(emit, p, f, edge, width, alpha, transform: tr)
        }
        func top(_ p: CGMutablePath) {
            p.move(-40, 379)
            p.arc(-18, 205, 122 + roll, 29 + lift, 387 + roll, 24 + lift)
            p.arc(632 + roll, 12 + lift, 781 + roll, 133 + lift, 785 + roll, 259 + lift)
            p.arc(790 + roll, 328 + lift, 760 + roll, 353 + lift, 704 + roll, 284 + lift)
            p.quad(690 + roll, 265 + lift, 677 + roll, 244 + lift)
        }
        func inside(_ p: CGMutablePath) {
            p.arc(639 + roll, 340 + lift, 643 + roll, 479, 738 + roll, 546)
            p.arc(840 + roll, 623, 989, 611 + lift, 1100, 613 + lift)
            p.line(right, 612 + lift)
        }
        path(base) { p in
            top(p)
            inside(p)
            p.line(right, 735)
            p.line(-40, 735)
            p.closeSubpath()
        }
        // Deep, tapering shadows curl back up from the foot of the breaker.
        path(deep) { p in
            p.move(-20, 306)
            p.arc(61, 108, 513, 41, 723, 239)
            p.line(677 + roll, 244 + lift)
            p.arc(639 + roll, 340 + lift, 643 + roll, 479, 738 + roll, 546)
            p.arc(843 + roll, 626, 974, 609 + lift, 1110, 613 + lift)
            p.arc(972, 624, 817, 627, 733, 584)
            p.arc(655, 548, 623, 447, 593 + roll, 377)
            p.arc(573 + roll, 486, 648, 533, 620, 543)
            p.arc(585, 544, 527 + roll, 436, 531 + roll, 325)
            p.arc(485 + roll, 442, 599, 593, 563 + roll, 583)
            p.arc(511 + roll, 555, 477 + roll, 433, 466, 354)
            p.arc(441, 452, 517, 555, 484, 544)
            p.arc(425, 537, 420 + roll, 353, 406 + roll, 312)
            p.arc(385 + roll, 403, 412, 530, 453 + roll, 583)
            p.arc(483, 623, 393, 607, 367, 494)
            p.quad(341, 413, 343 + roll, 319)
            p.arc(316 + roll, 412, 326, 482, 351, 539)
            p.arc(306, 515, 292, 435, 306 + roll, 348)
            p.arc(274 + roll, 398, 316, 531, 295, 544)
            p.arc(278, 540, 253, 490, 259 + roll, 413)
            p.arc(227, 456, 265, 530, 243, 528)
            p.arc(209, 522, 219, 431, 235 + roll, 377)
            p.arc(168, 458, 206, 552, 207, 575)
            p.arc(129, 567, 156, 398, 200 + roll, 323)
            p.arc(156, 376, 161, 495, 124, 502)
            p.arc(75, 512, 110, 373, 152 + roll, 301)
            p.arc(58, 397, 82, 554, 79, 566)
            p.arc(68, 586, 14, 539, 41, 394)
            p.quad(-1, 565, -28, 610)
            p.closeSubpath()
        }
        path(shade(0x5841c9, 0x412c97), nil, 1, 0.65) { p in
            p.move(5, 345)
            p.arc(32, 150, 347, 107, 548, 122)
            p.arc(374, 182, 227 + roll, 292, 196, 376)
            p.quad(209, 319, 254 + roll, 252)
            p.quad(177, 286, 141 + roll, 403)
            p.quad(149, 317, 199 + roll, 253)
            p.quad(70, 276, 38, 459)
            p.quad(27, 381, 5, 345)
        }
        path(shade(0x4430a7, 0x2b1a72), nil, 1, 0.66) { p in
            p.move(127, 255)
            p.arc(292, 101, 567, 107, 686, 221)
            p.line(677 + roll, 244 + lift)
            p.quad(646 + roll, 277 + lift, 608, 239)
            p.arc(571, 199, 589, 280, 545, 269)
            p.arc(523, 267, 495, 177, 480, 240)
            p.arc(464, 304, 425, 210, 421, 257)
            p.arc(410, 298, 359, 192, 349, 243)
            p.arc(342, 284, 307, 205, 269, 242)
            p.quad(214, 174, 127, 255)
        }
        func lip(_ p: CGMutablePath, _ inset: CGFloat) {
            let u = roll * 0.47
            let a = lift * 0.6 - inset
            p.arc(651 + u, 193 + a, 657 + u, 292 + a + lobe(1), 618 + u, 234 + a + lobe(1))
            p.arc(596 + u, 196 + a, 582 + u, 168 + a, 565 + u, 225 + a + lobe(2))
            p.arc(548 + u, 285 + a + lobe(2), 527 + u, 184 + a, 502 + u, 175 + a)
            p.arc(480 + u, 166 + a, 494 + u, 258 + a + lobe(3), 456 + u, 217 + a + lobe(3))
            p.arc(425 + u, 187 + a, 427 + u, 194 + a, 421 + u, 231 + a + lobe(4))
            p.arc(413 + u, 283 + a + lobe(4), 374 + u, 191 + a, 362 + u, 195 + a)
            p.arc(347 + u, 199 + a, 368 + u, 278 + a + lobe(5), 320 + u, 229 + a + lobe(5))
            p.arc(295 + u, 201 + a, 293 + u, 198 + a, 284 + u, 227 + a + lobe(6))
            p.arc(265 + u, 275 + a + lobe(6), 244 + u, 163 + a, 184 + u, 184 + a)
            p.arc(103 + u, 206 + a, 48, 258 + a, 6, 391)
            p.quad(-13, 465, -25, 519)
        }
        path(rim, line, 1.2) { p in
            top(p)
            lip(p, 0)
            p.closeSubpath()
        }
        path(shade(0x8c7bf7, 0x856ff2)) { p in
            p.move(-40, 379)
            p.arc(-18, 205, 122 + roll, 29 + lift, 387 + roll, 24 + lift)
            p.arc(632 + roll, 12 + lift, 781 + roll, 133 + lift, 785 + roll, 259 + lift)
            p.arc(784 + roll, 304 + lift, 750 + roll, 331 + lift, 706 + roll, 261 + lift)
            p.quad(690 + roll, 237 + lift, 677 + roll, 228 + lift)
            lip(p, 19)
            p.closeSubpath()
        }
        path(upper) { p in
            p.move(-40, 379)
            p.arc(-18, 205, 122 + roll, 29 + lift, 387 + roll, 24 + lift)
            p.arc(624 + roll, 14 + lift, 775 + roll, 128 + lift, 781 + roll, 246 + lift)
            p.arc(779 + roll, 302 + lift, 745 + roll, 304 + lift, 708 + roll, 249 + lift)
            p.quad(690 + roll, 225 + lift, 677 + roll, 215 + lift)
            lip(p, 31)
            p.closeSubpath()
        }
        path(nil, line, 1.1, 0.93) { p in
            top(p)
            inside(p)
        }
        // Ribbons slide with the water under the curl. Narrow glints stay
        // clear of the centre so the capacity measurement is easy to read.
        path(shade(0x7456f7, 0x5a3bcb), nil, 1, 0.69) { p in
            p.move(-14, 596 + lift)
            p.arc(81, 658 + lift, 113, 682, 250, 703)
            p.line(-15, 708)
            p.move(79, 650)
            p.arc(167, 702, 301, 700, 351, 719)
            p.quad(120, 692, 79, 650)
            p.move(341 + roll, 649)
            p.arc(455, 660, 506, 709, 578, 717)
            p.quad(358, 694, 341 + roll, 649)
            p.move(580 + roll, 632 + lift)
            p.quad(758, 648, 853, 714)
            p.quad(679, 697, 580 + roll, 632 + lift)
            p.move(769 + roll, 620)
            p.arc(903 + roll, 647, 990, 629 + lift, right, 626 + lift)
            p.line(right, 724)
            p.arc(1034, 659, 830 + roll, 691, 769 + roll, 620)
        }
        path(nil, 0xfff7df, 1.04, 0.78) { p in
            let a = lift * 0.94
            let b = roll * 0.67
            p.move(447 + b, 39 + a)
            p.quad(456 + b, 44 + a, 460 + b, 48 + a)
            p.move(497 + b, 43 + a)
            p.quad(531 + b, 53 + a, 552 + b, 94 + a)
            p.move(552 + b, 44 + a)
            p.quad(586 + b, 65 + a, 608 + b, 114 + a)
            p.move(634 + b, 94 + a)
            p.line(647 + b, 108 + a)
            p.move(670 + b, 127 + a)
            p.quad(688 + b, 133 + a, 697 + b, 149 + a)
            p.move(72 + b, 313)
            p.arc(34 + b, 371, 38 + b, 453, 67 + b, 515)
            p.move(104 + b, 472)
            p.quad(91 + b, 352, 148 + b, 279)
            p.move(188 + b, 256)
            p.quad(198 + b, 238, 210 + b, 229)
            p.move(85 + b, 603 + a)
            p.quad(122 + b, 631 + a, 179 + b, 638 + a)
            p.move(223 + b, 633 + a)
            p.line(236 + b, 639 + a)
            p.move(737 + b, 661 + a)
            p.quad(817 + b, 688 + a, 890 + b, 692 + a)
        }
        // A bead forms at the tip, accelerates, then rejoins the next band.
        let dropY = origin + (321 + lift) * sy
        let coastY: CGFloat = 405
        let room = coastY - dropY
        if room > 8 {
            for i in 0..<2 {
                let u = (phase / (2 * .pi) * 8 + Double(i) * 0.24).truncatingRemainder(dividingBy: 1)
                let alpha = max(0, min(1, min((u - 0.06) * 12, (0.94 - u) * 12)))
                let r = (i == 0 ? 4.6 : 2.9) * min(1, room / 58)
                let drop = CGMutablePath()
                let tip = (759 + roll) * sx + 9 * sin(u * 2.4) + CGFloat(i) * 7
                let falling = min(1, u / 0.93)
                let y = dropY + room * falling * falling
                drop.move(tip - r, y - 2.8 * r)
                drop.arc(tip + r * 2.1, y - r, tip + r, y + r * 1.1, tip, y + r)
                drop.quad(tip - r * 1.3, y + r, tip - r, y - 2.8 * r)
                brush(emit, drop, rim, line, 0.85, alpha)
            }
        }
    }
}

/// A small island accompanies an empty result. It reuses the same palm,
/// outlines and shallow water while leaving the surrounding panel clear.
extension CoastArt {
    func island(_ emit: (Mark) -> Void) {
        let disk = CGMutablePath()
        disk.oval(143, 26, 16, 16)
        brush(emit, disk, shade(0xffbd8e, 0xffdfa1))
        let birds = CGMutablePath()
        birds.move(92, 18)
        birds.quad(98, 14, 104, 21)
        birds.quad(110, 14, 116, 18)
        birds.move(112, 30)
        birds.quad(117, 27, 121, 32)
        birds.quad(125, 27, 130, 30)
        brush(emit, birds, nil, shade(0x4a3d73, 0xd5c4fa), 1.2)
        palm(emit, x: 68, y: 79, height: 54, lean: -19, id: 0)
        let island = CGMutablePath()
        island.move(16, 90)
        island.arc(37, 89, 41, 73, 68, 74)
        island.quad(84, 76, 106, 72)
        island.quad(124, 68, 146, 82)
        island.quad(152, 85, 174, 90)
        island.closeSubpath()
        brush(emit, island, shade(0xffd7b9, 0xe8979d), pen, 1.2)
        let froth = CGMutablePath()
        froth.move(6, 89)
        froth.quad(21, 95, 38, 88)
        froth.quad(48, 95, 71, 88)
        froth.quad(91, 96, 111, 88)
        froth.quad(129, 95, 143, 88)
        froth.quad(158, 94, 182, 89)
        froth.quad(148, 98, 78, 96)
        froth.quad(24, 96, 6, 89)
        brush(emit, froth, shade(0x947df0, 0x8773ed), shade(0x6645cc, 0xb1a7ff), 1.25)
        let reflection = CGMutablePath()
        reflection.move(31, 101)
        reflection.line(82, 101)
        reflection.move(91, 101)
        reflection.line(130, 101)
        reflection.move(79, 107)
        reflection.line(108, 107)
        reflection.move(136, 101)
        reflection.line(145, 101)
        brush(emit, reflection, nil, shade(0xbdadea, 0x9d8bea), 1.45)
    }
}
