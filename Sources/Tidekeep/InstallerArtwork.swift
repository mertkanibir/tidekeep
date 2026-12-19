#if GALLERY
import AppKit
import SwiftUI

/// Finder supplies the two draggable icons and their labels. Keep those hit
/// targets clear of all artwork and bake only the instructions and scenery.
struct InstallerArtwork: View {
    private let width: CGFloat = 700
    private let height: CGFloat = 434

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Harbor()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Install Tidekeep")
                        .font(.system(size: 31, weight: .bold, design: .rounded)).tracking(-0.65)
                    Text("Drag Tidekeep into Applications.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.leading, 36)
                .foregroundStyle(.white)
            }
            .frame(height: 159)
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0xeaf5fc), Color(hex: 0xf8fafe)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach([182, 518], id: \.self) { center in
                    Circle().fill(.white.opacity(0.80))
                        .overlay(Circle().strokeBorder(Color(hex: 0xcbe4f3), lineWidth: 1))
                        .shadow(color: Color(hex: 0x214f84).opacity(0.06), radius: 12, y: 5)
                        .frame(width: 124, height: 124).position(x: CGFloat(center), y: 104)
                }
                Image(systemName: "arrow.right")
                    .font(.system(size: 42, weight: .medium, design: .rounded))
                    .foregroundStyle(
                        .linearGradient(
                            colors: [Color(hex: 0x379fde), Color(hex: 0x0769b6)],
                            startPoint: .leading, endPoint: .trailing)
                    )
                    .position(x: 350, y: 104)
                VStack(spacing: 0) {
                    Spacer()
                    Divider().padding(.horizontal, 28)
                    HStack {
                        Text("LOCAL PREVIEW").font(.system(size: 10.5, weight: .bold)).tracking(1.1)
                        Spacer()
                        #if arch(arm64)
                        Text("macOS 15 or later  ·  Apple silicon")
                        #else
                        Text("macOS 15 or later  ·  Intel")
                        #endif
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: 0x405d79))
                    .padding(.horizontal, 32).padding(.vertical, 18)
                }
            }
        }
        .background(Color.white)
        .frame(width: width, height: height)
        .environment(\.colorScheme, .light)
    }

    @MainActor static func export(in directory: URL) throws {
        let size = CGSize(width: 700, height: 434)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.setFrameOrigin(CGPoint(x: -3000, y: -3000))
        let view = NSHostingView(rootView: InstallerArtwork())
        view.frame = CGRect(origin: .zero, size: size)
        window.contentView = view
        window.orderBack(nil)
        defer { window.close() }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.55))
        view.layoutSubtreeIfNeeded()
        for scale in [1, 2] {
            guard
                let image = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 700 * scale,
                    pixelsHigh: 434 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                    isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else {
                throw CocoaError(.coderInvalidValue)
            }
            image.size = size
            view.cacheDisplay(in: view.bounds, to: image)
            guard let bytes = image.representation(using: .png, properties: [:]) else {
                throw CocoaError(.coderInvalidValue)
            }
            let file = scale == 1 ? "Installer.png" : "Installer@2x.png"
            try bytes.write(to: directory.appendingPathComponent(file))
        }
    }
}
#endif
