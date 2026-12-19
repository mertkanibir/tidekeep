#if GALLERY
import AppKit
import SwiftUI
import TideCore

/// A scripted visual regression tour through the real views. Compiled only
/// by Scripts/tour.sh, always with the isolated, in-memory sample workspace.
@MainActor
struct TourCapture {
    let window: NSWindow
    let host: NSView
    let model: Workspace
    let folder: URL
    private let width = 1600
    private let height = 1000
    private let fps = 30

    private func snapshot(_ time: Double? = nil) throws -> CGImage {
        if let time {
            func scrub(_ node: NSView) {
                if let view = node as? OceanPlaybackView { view.renderSampleTime(time) }
                for child in node.subviews { scrub(child) }
            }
            scrub(host)
            CATransaction.flush()
        }
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.coderInvalidValue)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw CocoaError(.coderInvalidValue) }
        return image
    }

    func run() throws {
        guard let path = ProcessInfo.processInfo.environment["TIDEKEEP_FFMPEG"] else {
            throw CocoaError(.fileNoSuchFile)
        }
        let process = Process()
        let pipe = Pipe()
        let output = folder.appendingPathComponent("Tidekeep.mp4")
        process.executableURL = URL(fileURLWithPath: path)
        process.standardInput = pipe
        process.arguments = [
            "-nostdin", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra",
            "-s", "\(width)x\(height)", "-r", "\(fps)", "-i", "pipe:0",
            "-vf", "scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-an", "-c:v", "libx264", "-crf", "16", "-threads", "4", "-preset", "fast",
            "-movflags", "+faststart", output.path,
        ]
        try process.run()
        let writer = pipe.fileHandleForWriting
        var completed = false
        defer {
            if !completed {
                try? writer.close()
                if process.isRunning { process.terminate() }
            }
        }
        guard
            let canvas = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                    | CGImageAlphaInfo.premultipliedFirst.rawValue
            ), let buffer = canvas.data
        else { throw CocoaError(.coderInvalidValue) }
        let base = CGRect(x: 0, y: 0, width: width, height: height)
        let backdrop = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [
                CGColor(srgbRed: 0.035, green: 0.12, blue: 0.235, alpha: 1),
                CGColor(srgbRed: 0.05, green: 0.24, blue: 0.33, alpha: 1),
                CGColor(srgbRed: 0.025, green: 0.09, blue: 0.165, alpha: 1),
            ] as CFArray,
            locations: nil)!
        canvas.drawLinearGradient(
            backdrop, start: CGPoint(x: 0, y: 0), end: CGPoint(x: width, y: height), options: [])
        for n in 0...12 {
            let x = CGFloat(n)
            canvas.setStrokeColor(CGColor(gray: 1, alpha: 0.032))
            canvas.setLineWidth(2)
            canvas.strokeEllipse(
                in: CGRect(x: -430 - 37 * x, y: 510 - 24 * x, width: 1280 + 76 * x, height: 720 + 48 * x))
        }
        guard let bg = canvas.makeImage() else { throw CocoaError(.coderInvalidValue) }
        let context = NSGraphicsContext(cgContext: canvas, flipped: false)
        let schedule = [81, 51, 63, 66, 75, 32, 24, 47, 64, 88, 64]
        let total = schedule.reduce(0, +)
        var index = 0
        var frame = 0
        var last: CGImage?
        let mark =
            NSImage(named: "Tidekeep")
            ?? Bundle.main.url(forResource: "Tidekeep", withExtension: "icns").flatMap(
                NSImage.init(contentsOf:))
        func text(_ value: String, at point: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight) {
            let string = NSAttributedString(
                string: value,
                attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            string.draw(at: point)
        }
        func show(_ caption: String, dark: Bool = false, animated: Bool = false, hold: TimeInterval = 0.74)
            throws
        {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: hold))
            let length = schedule[index]
            var current = try snapshot(animated ? Double(frame) / Double(fps) : nil)
            for local in 0..<length {
                try autoreleasepool {
                    if animated && local % 2 == 0 { current = try snapshot(Double(frame) / Double(fps)) }
                    let progress = min(1, Double(local) / 11)
                    let eased = progress * progress * (3 - 2 * progress)
                    let zoom = last == nil ? (0.962 + 0.038 * eased) : 1
                    let rect = CGRect(
                        x: 800 - 626 * zoom, y: 530 - 423.7 * zoom, width: 1252 * zoom, height: 847.4 * zoom)
                    canvas.draw(bg, in: base)
                    canvas.saveGState()
                    let card = CGPath(roundedRect: rect, cornerWidth: 23, cornerHeight: 23, transform: nil)
                    canvas.setShadow(
                        offset: CGSize(width: 0, height: -7), blur: 28, color: CGColor(gray: 0, alpha: 0.37))
                    canvas.addPath(card)
                    canvas.setFillColor(CGColor(gray: 0.10, alpha: 1))
                    canvas.fillPath()
                    canvas.restoreGState()
                    canvas.saveGState()
                    canvas.addPath(card)
                    canvas.clip()
                    if let last, progress < 1 { canvas.draw(last, in: rect) }
                    canvas.setAlpha(eased)
                    canvas.interpolationQuality = .high
                    canvas.draw(current, in: rect)
                    canvas.setAlpha(1)
                    for (offset, color) in [NSColor.systemRed, NSColor.systemYellow, NSColor.systemGreen]
                        .enumerated()
                    {
                        canvas.setFillColor(color.cgColor)
                        canvas.fillEllipse(
                            in: CGRect(
                                x: rect.minX + 17 + CGFloat(offset * 21), y: rect.maxY - 26, width: 13,
                                height: 13))
                    }
                    canvas.restoreGState()
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = context
                    mark?.draw(in: CGRect(x: 171, y: 35, width: 50, height: 50))
                    text("Tidekeep", at: CGPoint(x: 230, y: 45), size: 26, color: .white, weight: .bold)
                    canvas.setFillColor(CGColor(gray: 1, alpha: 0.24))
                    canvas.fill(CGRect(x: 375, y: 47, width: 1.2, height: 26))
                    text(
                        caption, at: CGPoint(x: 400, y: 45), size: 24, color: NSColor(white: 1, alpha: 0.92),
                        weight: .medium)
                    text(
                        "SAMPLE", at: CGPoint(x: 1332, y: 49), size: 16, color: NSColor(white: 1, alpha: 0.65),
                        weight: .bold)
                    NSGraphicsContext.restoreGraphicsState()
                    canvas.setFillColor(CGColor(srgbRed: 0.24, green: 0.87, blue: 0.86, alpha: 1))
                    canvas.fill(
                        CGRect(x: 0, y: 0, width: Double(frame + 1) / Double(total) * Double(width), height: 4))
                    try writer.write(
                        contentsOf: Data(bytesNoCopy: buffer, count: width * height * 4, deallocator: .none))
                    frame += 1
                }
            }
            last = current
            index += 1
        }
        model.showExample()
        try show("Explore your storage by project.", animated: true, hold: 1.05)
        try show("The harbor follows your Mac’s appearance.", dark: true, animated: true)
        model.navigate(.map)
        try show("Follow the largest folders in the storage map.")
        model.navigate(.large)
        try show("Compare file types, allocated space and logical size.")
        model.navigate(.planner)
        try show("Set a target and see which caches could cover it.")
        model.navigate(.caches)
        try show("Choose each cache yourself.")
        guard let first = model.eligible.first, let lastItem = model.eligible.last else {
            throw ScanError.malformed
        }
        model.toggleSelection(first)
        try show("Choose each cache yourself.", hold: 0.33)
        model.toggleSelection(lastItem)
        try show("Pinned projects stay protected.", hold: 0.33)
        model.navigate(.review)
        try show("Review exact paths before any move.", dark: true)
        model.prepare()
        guard case .confirmation(let draft) = model.panel, draft.plan == nil else { throw ScanError.malformed }
        model.execute(draft, simulateChange: true)
        try show("A build started in Orbit. No folders moved.", dark: true, hold: 1.42)
        guard model.result?.moved == 0, model.result?.simulated == true else { throw ScanError.malformed }
        model.showExample()
        try show("github.com/mertkanibir/tidekeep", animated: true, hold: 1.02)
        try writer.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0, frame == total else { throw CocoaError(.fileWriteUnknown) }
        completed = true
        print("Wrote \(frame) sample frames.")
    }
}
#endif
