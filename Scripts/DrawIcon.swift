// Run with swift Scripts/DrawIcon.swift from the root of the repository.
import AppKit

let output = URL(fileURLWithPath: "Resources", isDirectory: true)
let icons = URL(fileURLWithPath: ".build/Tidekeep.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)

guard
    let art = NSImage(contentsOf: output.appendingPathComponent("Crest.png"))?.cgImage(
        forProposedRect: nil, context: nil, hints: nil)
else { fatalError("Crest.png is required") }

func icon(_ pixels: Int) -> Data {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    let box = CGRect(x: 96, y: 96, width: 832, height: 832)
    let path = CGPath(roundedRect: box, cornerWidth: 188, cornerHeight: 188, transform: nil)
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -10 * scale), blur: 23 * scale, color: CGColor(gray: 0, alpha: 0.33))
    context.addPath(path)
    context.fillPath()
    context.restoreGState()
    context.addPath(path)
    context.clip()
    context.interpolationQuality = .high
    context.draw(art, in: box)
    context.setLineWidth(12)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.24))
    context.addPath(path)
    context.strokePath()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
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
