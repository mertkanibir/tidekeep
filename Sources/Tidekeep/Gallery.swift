#if GALLERY
import AppKit
import SwiftUI
import TideCore

/// Offscreen rendering for repeatable visual checks. This target cannot request
/// folder access. It uses only the sample dataset and an in-memory history.
@main
struct Gallery {
    @MainActor
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = Workspace(isolated: true)
        let narrow = CommandLine.arguments.contains("--compact")
        let size = narrow ? CGSize(width: 970, height: 650) : CGSize(width: 1160, height: 785)
        let rect = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(CGPoint(x: -3000, y: -3000))
        let host = NSHostingView(rootView: RootView(workspace: model))
        host.frame = rect
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        if CommandLine.arguments.contains("--tour") {
            try TourCapture(window: window, host: host, model: model, folder: folder).run()
            return
        }
        func render(_ name: String, dark: Bool = false) throws {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.95))
            window.displayIfNeeded()
            host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw CocoaError(.coderInvalidValue)
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw CocoaError(.coderInvalidValue)
            }
            try data.write(to: folder.appendingPathComponent(name + ".png"))
        }
        try render("start")
        model.showExample()
        try render("overview")
        try render("night", dark: true)
        if CommandLine.arguments.contains("--quick") { return }
        model.navigate(.map)
        try render("map")
        model.navigate(.planner)
        try render("planner")
        model.navigate(.caches)
        for candidate in model.eligible { model.toggleSelection(candidate) }
        try render("developer")
        model.navigate(.review)
        try render("review", dark: true)
        model.navigate(.large)
        try render("large")
        model.navigate(.pins)
        try render("protected")
    }
}
#endif
