#if GALLERY
import AppKit
import SwiftUI

/// Finder supplies the two draggable icons and their labels. Keep those hit
/// targets clear of all artwork and bake only the instructions and scenery.
struct InstallerArtwork: View {
    private let width: CGFloat = 700
    private let height: CGFloat = 434

    var body: some View {
        ZStack {
            WaterPlate()
            LinearGradient(
                colors: [Color(hex: 0x021738).opacity(0.43), .clear, Color(hex: 0x021738).opacity(0.17)],
                startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "water.waves").font(.system(size: 28, weight: .medium))
                    Text("Tidekeep").font(.system(size: 34, weight: .semibold)).tracking(-0.95)
                }
                Text("Drag Tidekeep into Applications.").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.94))
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 44)
            .position(x: width / 2, y: 81)
            Image(nsImage: OceanArt.lens).resizable().scaledToFit()
                .frame(width: 125, height: 125)
                .shadow(color: .black.opacity(0.20), radius: 8, y: 4)
                .position(x: 594, y: 81)
            let glass = RoundedRectangle(cornerRadius: 32, style: .continuous)
            ZStack {
                OceanGlass()
                LinearGradient(
                    colors: [.white.opacity(0.1), Color(hex: 0xcbe5fa).opacity(0.43)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: width - 60, height: 222)
            .clipShape(glass)
            .overlay(glass.strokeBorder(.white.opacity(0.7), lineWidth: 1))
            .shadow(color: Color(hex: 0x051a42).opacity(0.2), radius: 13, y: 9)
            .position(x: width / 2, y: 265)
            Image(systemName: "arrow.right")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(
                    .linearGradient(
                        colors: [Color(hex: 0x328ee6), Color(hex: 0x084ad7)], startPoint: .leading,
                        endPoint: .trailing)
                )
                .frame(width: 64, height: 64)
                .background(.white.opacity(0.37), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.66)))
                .position(x: width / 2, y: 263)
            HStack {
                Text("Local preview  ·  0.2")
                Spacer()
                #if arch(arm64)
                Text("macOS 15 or later  ·  Apple silicon")
                #else
                Text("macOS 15 or later  ·  Intel")
                #endif
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.83))
            .padding(.horizontal, 44)
            .position(x: width / 2, y: 404)
        }
        .background(Color(hex: 0x041738))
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
