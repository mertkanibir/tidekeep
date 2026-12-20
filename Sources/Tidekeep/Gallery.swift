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
        if CommandLine.arguments.contains("--installer") {
            try InstallerArtwork.export(in: folder)
            return
        }
        let model = Workspace(isolated: true)
        if CommandLine.arguments.contains("--tour") {
            try TourCapture(model: model, folder: folder).run()
            return
        }
        let narrow = CommandLine.arguments.contains("--compact")
        let size: CGSize
        if narrow {
            size = CGSize(width: 970, height: 650)
        } else if CommandLine.arguments.contains("--wide") {
            size = CGSize(width: 1728, height: 930)
        } else if CommandLine.arguments.contains("--tall") {
            size = CGSize(width: 970, height: 1130)
        } else {
            size = CGSize(width: 1176, height: 784)
        }
        let rect = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(CGPoint(x: -3000, y: -3000))
        let host = NSHostingView(rootView: RootView(workspace: model))
        host.frame = rect
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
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
        func panel<Content: View>(_ name: String, _ view: Content, dark: Bool = false) throws {
            let anchor = NSHostingView(
                rootView: view.foregroundStyle(Color.ink).background(Color.card)
                    .frame(width: 704, height: 630).background(Color.canvas).preferredColorScheme(
                        dark ? .dark : .light))
            let sheet = NSWindow(
                contentRect: NSRect(x: -3400, y: -3500, width: 704, height: 630), styleMask: .borderless,
                backing: .buffered, defer: false)
            sheet.isReleasedWhenClosed = false
            anchor.frame = NSRect(x: 0, y: 0, width: 704, height: 630)
            sheet.contentView = anchor
            sheet.orderBack(nil)
            defer { sheet.close() }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.75))
            sheet.displayIfNeeded()
            anchor.layoutSubtreeIfNeeded()
            guard let bitmap = anchor.bitmapImageRepForCachingDisplay(in: anchor.bounds) else {
                throw CocoaError(.coderInvalidValue)
            }
            anchor.cacheDisplay(in: anchor.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw CocoaError(.coderInvalidValue)
            }
            try data.write(to: folder.appendingPathComponent(name + ".png"))
        }
        if CommandLine.arguments.contains("--panels") {
            model.showExample()
            model.navigate(.review)
            try render("empty")
            model.navigate(.overview)
            model.panel = .preferences
            try render("preferences")
            model.panel = .guide
            try render("guide")
            model.dismissPanel()
            model.panel = .policy
            try render("policy")
            try render("policy-night", dark: true)
            model.panel = .quickOpen
            model.quickQuery = "Orbit"
            try render("open")
            model.panel = .details(model.candidates[1])
            try render("details")
            model.panel = nil
            let draft = Approval(candidates: model.eligible, revision: 1, plan: nil)
            try panel("confirm", PanelContent(model: model, panel: .confirmation(draft)))
            try panel("glance", Glance(model: model))
            model.panel = .about
            try render("about")
            return
        }
        try render("start")
        try render("starlight", dark: true)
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
        if let item = model.selection.last {
            model.panel = .details(item)
            try render("inspect")
            model.panel = nil
        }
        model.navigate(.review)
        try render("review", dark: true)
        model.navigate(.large)
        try render("large")
        model.navigate(.pins)
        try render("protected")
        model.navigate(.review)
        model.prepare()
        guard case .confirmation(let example) = model.panel, example.plan == nil else {
            throw ScanError.malformed
        }
        model.execute(example, simulateChange: true)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.12))
        guard model.result?.simulated == true, model.result?.moved == 0, model.selected.isEmpty else {
            throw ScanError.malformed
        }
        try render("changed", dark: true)
    }
}
#endif
