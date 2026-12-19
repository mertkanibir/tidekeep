// Run with swift Scripts/DrawIcon.swift from the root of the repository.
import AppKit

let output = URL(fileURLWithPath: "Resources", isDirectory: true)
let icons = URL(fileURLWithPath: ".build/Tidekeep.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)

func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: a)
}

func icon(_ pixels: Int) -> Data {
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: scale, y: -scale)

    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func path(_ values: [CGFloat]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: p(values[0], values[1]))
        for i in stride(from: 2, to: values.count, by: 2) { path.addLine(to: p(values[i], values[i + 1])) }
        path.closeSubpath()
        return path
    }
    func fill(_ shape: CGPath, _ tint: CGColor) {
        ctx.setFillColor(tint)
        ctx.addPath(shape)
        ctx.fillPath()
    }
    func gradient(_ shape: CGPath, _ from: CGPoint, _ to: CGPoint, _ shades: [CGColor]) {
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let grad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: shades as CFArray, locations: nil)!
        ctx.drawLinearGradient(
            grad, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> CGPath {
        CGPath(
            roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r,
            transform: nil)
    }
    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: CGColor) {
        fill(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil), c)
    }

    let square = rect(96, 96, 832, 832, 190)
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 30 * scale, color: color(0x06162c, 0.38))
    fill(square, color(0x0c2440))
    ctx.setShadow(offset: .zero, blur: 0)
    ctx.addPath(square)
    ctx.clip()
    gradient(square, p(510, 80), p(510, 816), [color(0x061633), color(0x174684), color(0x29bdd0)])
    for (x, y, r) in [
        (271, 212, 6), (782, 193, 5), (210, 295, 4), (674, 242, 7), (344, 173, 5), (824, 256, 3), (405, 258, 4),
    ] {
        circle(CGFloat(x), CGFloat(y), CGFloat(r), color(0xb9faff, 0.9))
    }
    let glow = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(0xffdf92, 0.94), color(0xffbc58, 0)] as CFArray, locations: nil)!
    ctx.drawRadialGradient(
        glow, startCenter: p(512, 366), startRadius: 0, endCenter: p(512, 366), endRadius: 288, options: [])
    for x: CGFloat in [80, 944] {
        gradient(
            path([512, 350, x, 304, x, 574, 512, 386]), p(512, 366), p(x, 438),
            [color(0xffefbf, 0.95), color(0xffd38b, 0.48), color(0xfff0a2, 0.02)])
    }

    let tower = path([425, 422, 599, 422, 662, 782, 362, 782])
    ctx.setShadow(offset: CGSize(width: 0, height: -9 * scale), blur: 19 * scale, color: color(0x08244f, 0.65))
    fill(tower, color(0xfaf8da))
    ctx.setShadow(offset: .zero, blur: 0)
    gradient(
        tower, p(402, 540), p(624, 540), [color(0x91cbdd), color(0xffffed), color(0xffefd7), color(0x779fcc)])
    ctx.saveGState()
    ctx.addPath(tower)
    ctx.clip()
    gradient(
        path([390, 556, 640, 448, 640, 529, 380, 649]), p(396, 547), p(635, 547),
        [color(0xb03945), color(0xff7155), color(0xef493f), color(0xab2842)])
    fill(rect(492, 615, 40, 67, 18), color(0x133464))
    ctx.restoreGState()
    fill(rect(435, 307, 154, 112, 12), color(0x092044))
    gradient(
        rect(452, 320, 120, 88, 6), p(512, 320), p(512, 408),
        [color(0xff922b), color(0xffec8d), color(0xffb24b)])
    circle(512, 363, 37, color(0xfffeed))
    fill(rect(502, 200, 20, 60, 9), color(0xfc7a54))
    gradient(
        path([390, 307, 512, 224, 634, 307]), p(420, 244), p(572, 315),
        [color(0xffb654), color(0xff6952), color(0xbc3549)])
    fill(rect(391, 299, 242, 21, 10), color(0x10294b))
    fill(rect(386, 402, 252, 35, 12), color(0x0a254e))
    fill(rect(387, 402, 250, 7, 3), color(0x4c88a8))

    func wave(_ y: CGFloat, _ phase: CGFloat, _ crest: Int, _ base: Int) {
        let shape = CGMutablePath()
        shape.move(to: p(48, y))
        shape.addCurve(to: p(520, y + phase), control1: p(258, y - 140), control2: p(338, y + phase - 78))
        shape.addCurve(to: p(974, y - 40), control1: p(730, y + phase + 90), control2: p(780, y - 112))
        shape.addLine(to: p(974, 960))
        shape.addLine(to: p(48, 960))
        shape.closeSubpath()
        ctx.setShadow(
            offset: CGSize(width: 0, height: 4 * scale), blur: 11 * scale, color: color(0x002145, 0.18))
        fill(shape, color(crest))
        ctx.setShadow(offset: .zero, blur: 0)
        gradient(shape, p(418, y - 68), p(510, y + 150), [color(crest), color(base)])
        ctx.setStrokeColor(color(0xf2ffff, 0.4))
        ctx.setLineWidth(5)
        ctx.addPath(shape)
        ctx.strokePath()
    }
    wave(671, 42, 0x96fcec, 0x008fba)
    wave(799, -50, 0x25d0e8, 0x0863bc)
    wave(842, 32, 0x1089cd, 0x072a75)
    ctx.setLineWidth(10)
    ctx.setStrokeColor(color(0xc8eeff, 0.22))
    ctx.addPath(square)
    ctx.strokePath()
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let name = "icon_\(size)x\(size)" + (multiplier == 2 ? "@2x" : "") + ".png"
        let data = icon(size * multiplier)
        try data.write(to: icons.appendingPathComponent(name))
        if size == 256 && multiplier == 1 {
            try data.write(to: output.appendingPathComponent("Mark.png"))
        }
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", output.appendingPathComponent("Tidekeep.icns").path, icons.path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
