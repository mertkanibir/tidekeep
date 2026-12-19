#if GALLERY
import AppKit
import SwiftUI
import TideCore

/// A reproducible film, composed from native SwiftUI layers and the two bundled
/// ocean loops. All interactions operate on an isolated in-memory workspace.
@MainActor
struct TourCapture {
    let model: Workspace
    let folder: URL
    private let size = CGSize(width: 1176, height: 784)
    private let width = 1536
    private let height = 1024
    private let fps = 24
    private let margin: CGFloat = 36
    private let lensLayer: CGFloat = 512

    private struct Scene {
        let layout: StageLayout
        let chrome: CGImage
        let lens: CGImage
        let reading: OceanFocus.Reading
        let value: CGImage
        let actions: CGImage
        let surface: CGImage?
        let modal: CGImage?
        let dark: Bool
        let frames: Int
    }

    private func image<V: View>(_ view: V, size: CGSize, dark: Bool, settle: TimeInterval = 0.12) throws
        -> CGImage
    {
        let bounds = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(CGPoint(x: -3800, y: -3300))
        let content = view.frame(width: size.width, height: size.height)
            .foregroundStyle(Color.ink).tint(Color.ocean)
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: content)
        host.frame = bounds
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: settle))
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw CocoaError(.coderInvalidValue)
        }
        host.cacheDisplay(in: bounds, to: bitmap)
        guard let cg = bitmap.cgImage else { throw CocoaError(.coderInvalidValue) }
        return cg
    }

    private func capture(_ frames: Int, dark: Bool) throws -> Scene {
        let layout = StageLayout(size: size, open: model.isExpanded)
        let pane = CGSize(width: layout.width + 2 * margin, height: layout.height + 2 * margin)
        let surface =
            layout.open
            ? try image(
                WorkSurface(model: model, layout: layout)
                    .frame(width: layout.width, height: layout.height), size: pane, dark: dark, settle: 0.72)
            : nil
        let glass = try image(
            DepthLens(model: model, diameter: 400, focused: false, showsReading: false),
            size: CGSize(width: lensLayer, height: lensLayer), dark: dark, settle: 0.92)
        let reading = model.focus.value(for: model)
        let value = try image(
            LensReadout(reading: reading, diameter: 400), size: CGSize(width: lensLayer, height: lensLayer),
            dark: dark)
        let actions = try image(
            LensActions(model: model, layout: layout), size: size, dark: dark)
        let controls = ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [.black.opacity(0.16), .clear, .clear, .black.opacity(0.12)],
                startPoint: .top, endPoint: .bottom)
            if !layout.open {
                DriveTitle(name: model.volume.name)
                    .position(x: layout.anchorX, y: layout.anchorY - layout.diameter * 0.66)
            }
            OceanHeader(model: model).frame(height: layout.top)
        }
        let chrome = try image(controls, size: size, dark: dark)
        var modal: CGImage?
        if let panel = model.modal {
            let sheet = ZStack {
                Color.black.opacity(0.28)
                PanelContent(model: model, panel: panel)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.38), radius: 32, y: 15)
            }
            modal = try image(sheet, size: size, dark: dark)
        }
        return Scene(
            layout: layout, chrome: chrome, lens: glass, reading: reading, value: value, actions: actions,
            surface: surface, modal: modal, dark: dark,
            frames: frames)
    }

    func run() throws {
        guard let path = ProcessInfo.processInfo.environment["TIDEKEEP_FFMPEG"],
            let sunrise = OceanArt.resource("Dawn", "mp4"), let evening = OceanArt.resource("Night", "mp4")
        else { throw CocoaError(.fileNoSuchFile) }
        var scenes: [Scene] = []
        var dark = false
        func record(_ count: Int) throws {
            try autoreleasepool { scenes.append(try capture(count, dark: dark)) }
        }
        try record(48)
        model.showExample()
        try record(70)
        model.navigate(.map)
        try record(52)
        model.navigate(.large)
        try record(44)
        model.navigate(.planner)
        try record(50)
        model.navigate(.caches)
        try record(42)
        guard let orbit = model.eligible.first(where: { $0.project == "Orbit" }),
            let second = model.eligible.first(where: { $0.path != orbit.path })
        else { throw ScanError.malformed }
        model.panel = .quickOpen
        model.quickQuery = "Orbit"
        try record(44)
        guard let match = QuickOpenIndex(report: model.report).results(for: model.quickQuery).selected
        else { throw ScanError.malformed }
        match.open(in: model)
        guard case .details(let opened) = model.panel, opened == orbit else { throw ScanError.malformed }
        try record(49)
        model.panel = nil
        model.toggleSelection(orbit)
        try record(27)
        model.toggleSelection(second)
        try record(32)
        model.panel = .preferences
        try record(32)
        let sunset = scenes.reduce(0) { $0 + $1.frames }
        dark = true
        try record(40)
        model.dismissPanel()
        try record(28)
        model.navigate(.review)
        try record(48)
        model.prepare()
        guard case .confirmation(let draft) = model.panel, draft.plan == nil else { throw ScanError.malformed }
        try record(48)
        model.execute(draft)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.1))
        guard model.result?.simulated == true, model.result?.moved == draft.candidates.count else {
            throw ScanError.malformed
        }
        try record(63)
        model.closeFolder()
        try record(55)

        let total = scenes.reduce(0) { $0 + $1.frames }
        let bytes = width * height * 4
        let input = Process()
        let pixels = Pipe()
        input.executableURL = URL(fileURLWithPath: path)
        input.standardOutput = pixels
        let blend =
            "[0:v][1:v]xfade=transition=fade:duration=1:offset=\(Double(sunset)/Double(fps)),format=bgra"
        input.arguments = [
            "-nostdin", "-v", "error", "-stream_loop", "-1", "-i", sunrise.path,
            "-stream_loop", "-1", "-i", evening.path, "-filter_complex", blend,
            "-frames:v", String(total), "-f", "rawvideo", "-pix_fmt", "bgra", "pipe:1",
        ]
        let encoder = Process()
        let output = Pipe()
        encoder.executableURL = URL(fileURLWithPath: path)
        encoder.standardInput = output
        encoder.arguments = [
            "-nostdin", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra",
            "-s", "\(width)x\(height)", "-r", String(fps), "-i", "pipe:0",
            "-vf", "scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-an", "-c:v", "libx264", "-crf", "16", "-threads", "4", "-preset", "fast",
            "-movflags", "+faststart", folder.appendingPathComponent("Tidekeep.mp4").path,
        ]
        let reader = pixels.fileHandleForReading
        let writer = output.fileHandleForWriting
        defer {
            try? reader.close()
            try? writer.close()
            for process in [encoder, input] where process.isRunning { process.terminate() }
        }
        try input.run()
        try encoder.run()
        guard
            let canvas = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                    | CGImageAlphaInfo.premultipliedFirst.rawValue),
            let buffer = canvas.data
        else { throw CocoaError(.coderInvalidValue) }
        canvas.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        canvas.interpolationQuality = .high
        let base = CGRect(origin: .zero, size: size)
        let open = StageLayout(size: size, open: true)
        let pane = CGRect(
            x: open.left - margin, y: open.edge - margin, width: open.width + 2 * margin,
            height: open.height + 2 * margin)
        func draw(_ image: CGImage?, _ frame: CGRect, opacity: CGFloat = 1) {
            guard let image, opacity > 0 else { return }
            canvas.setAlpha(min(1, opacity))
            canvas.draw(image, in: frame)
        }
        func mix(_ before: CGImage?, _ now: CGImage?, _ frame: CGRect, _ fraction: CGFloat) {
            if fraction >= 1 || before == nil {
                draw(now, frame, opacity: fraction)
            } else if fraction == 0 || now == nil {
                draw(before, frame, opacity: 1 - fraction)
            } else {
                // Interpolate premultiplied layers without darkening shared shapes.
                canvas.saveGState()
                canvas.setAlpha(1)
                canvas.clip(to: frame)
                canvas.beginTransparencyLayer(auxiliaryInfo: nil)
                canvas.setBlendMode(.plusLighter)
                draw(before, frame, opacity: 1 - fraction)
                draw(now, frame, opacity: fraction)
                canvas.endTransparencyLayer()
                canvas.restoreGState()
            }
        }
        var frame = 0
        for (index, scene) in scenes.enumerated() {
            let previous = scenes[max(0, index - 1)]
            let move = previous.layout.open != scene.layout.open
            let night = previous.dark != scene.dark
            let length = night ? fps : move ? 17 : 8
            for local in 0..<scene.frames {
                try autoreleasepool {
                    let data = reader.readData(ofLength: bytes)
                    guard data.count == bytes else { throw CocoaError(.fileReadCorruptFile) }
                    data.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), count: bytes)
                    let t: CGFloat = index == 0 ? 1 : min(1, CGFloat(local) / CGFloat(length))
                    let eased = t * t * (3 - 2 * t)
                    let p = night ? t : eased
                    func tween(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * p }
                    mix(previous.chrome, scene.chrome, base, p)
                    if move {
                        let amount = scene.layout.open ? p : 1 - p
                        draw(
                            scene.surface ?? previous.surface,
                            pane.offsetBy(dx: (1 - amount) * open.width, dy: 0), opacity: amount)
                    } else {
                        mix(previous.surface, scene.surface, pane, p)
                    }
                    let x = tween(previous.layout.anchorX, scene.layout.anchorX)
                    let y = tween(previous.layout.anchorY, scene.layout.anchorY)
                    let d = tween(previous.layout.diameter, scene.layout.diameter) * lensLayer / 400
                    let lens = CGRect(x: x - d / 2, y: size.height - y - d / 2, width: d, height: d)
                    mix(previous.lens, scene.lens, lens, p)
                    // A digit replacement must never blend two different readings.
                    if previous.reading != scene.reading && p < 1 {
                        let slide = p < 0.5 ? -p : 1 - p
                        draw(
                            p < 0.5 ? previous.value : scene.value, lens.offsetBy(dx: 0, dy: slide * 32),
                            opacity: min(1, abs(p - 0.5) * 2.6))
                    } else {
                        draw(scene.value, lens)
                    }
                    if move {
                        let key = p < 0.5 ? previous : scene
                        let yNow = tween(previous.layout.readoutY, scene.layout.readoutY)
                        let frame = base.offsetBy(dx: x - key.layout.anchorX, dy: key.layout.readoutY - yNow)
                        draw(key.actions, frame, opacity: min(1, abs(p - 0.5) * 2.8))
                    } else {
                        mix(previous.actions, scene.actions, base, p)
                    }
                    canvas.setAlpha(1)
                    for (offset, color) in [NSColor.systemRed, NSColor.systemYellow, NSColor.systemGreen]
                        .enumerated()
                    {
                        canvas.setFillColor(color.cgColor)
                        canvas.fillEllipse(
                            in: CGRect(x: 16 + 20 * offset, y: Int(size.height) - 28, width: 12, height: 12))
                    }
                    mix(previous.modal, scene.modal, base, p)
                    try writer.write(contentsOf: Data(bytesNoCopy: buffer, count: bytes, deallocator: .none))
                    frame += 1
                }
            }
        }
        try writer.close()
        encoder.waitUntilExit()
        input.waitUntilExit()
        guard encoder.terminationStatus == 0, input.terminationStatus == 0, frame == total else {
            throw CocoaError(.fileWriteUnknown)
        }
        print("Wrote \(frame) frames from the sample workspace.")
    }
}
#endif
