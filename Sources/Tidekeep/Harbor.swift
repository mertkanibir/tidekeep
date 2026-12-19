import AVFoundation
import CoreImage
import SwiftUI

/// One physical scene at the window level survives changes to both the
/// selected folder and the current tool. Assets are always local.
enum OceanArt {
    static let dawn = image("Dawn")
    static let midnight = image("Night")
    static let lens = image("Lens")
    static let moon = image("Moon")
    static let dawnGlass = diffuse(dawn)
    static let nightGlass = diffuse(midnight)
    // The still plate is diffused once at a reduced scale for a consistent
    // in-window material, including when the video is paused or occluded.
    private static func diffuse(_ image: NSImage) -> NSImage {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let source = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let result = source.clampedToExtent().applyingGaussianBlur(sigma: 17).cropped(to: source.extent)
        guard let bitmap = CIContext().createCGImage(result, from: source.extent) else { return image }
        return NSImage(cgImage: bitmap, size: image.size)
    }
    static func resource(_ name: String, _ ext: String) -> URL? {
        if let resource = Bundle.main.url(forResource: name, withExtension: ext) { return resource }
        #if DEBUG
        // SwiftPM command line builds can run outside the packaged .app.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return root.appending(path: "Resources/Scene/\(name).\(ext)")
        #else
        return nil
        #endif
    }
    static func image(_ name: String) -> NSImage {
        resource(name, "png").flatMap(NSImage.init(contentsOf:)) ?? NSImage(size: NSSize(width: 1, height: 1))
    }
}

struct WaterPlate: View {
    var diffuse = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { geo in
            Image(
                nsImage: diffuse
                    ? (scheme == .dark ? OceanArt.nightGlass : OceanArt.dawnGlass)
                    : (scheme == .dark ? OceanArt.midnight : OceanArt.dawn)
            )
            .resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }.accessibilityHidden(true)
    }
}

struct OceanScene: View {
    @AppStorage("animateWater") private var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(hex: 0x061930)
            ZStack {
                WaterPlate()
                if animate && !reduce {
                    OceanPlayback(night: scheme == .dark, active: phase == .active)
                }
            }
            .environment(\.colorScheme, scheme)
            .id(scheme)
            .transition(.opacity)
            .animation(reduce ? nil : .smooth(duration: 0.6), value: scheme)
            LinearGradient(
                colors: [.black.opacity(0.16), .clear, .clear, .black.opacity(0.12)],
                startPoint: .top, endPoint: .bottom)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A smaller crop of the same environment for supporting windows.
struct Harbor: View {
    var body: some View {
        ZStack {
            WaterPlate()
            LinearGradient(
                colors: [Color(hex: 0x00163a).opacity(0.87), .black.opacity(0.03)],
                startPoint: .leading, endPoint: .trailing)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct OceanPlayback: NSViewRepresentable {
    let night: Bool
    let active: Bool
    func makeNSView(context: Context) -> OceanPlaybackView { OceanPlaybackView() }
    func updateNSView(_ view: OceanPlaybackView, context: Context) {
        view.configure(night: night, active: active)
    }
    static func dismantleNSView(_ view: OceanPlaybackView, coordinator: ()) { view.releasePlayback() }
}

final class OceanPlaybackView: NSView {
    private var night: Bool?
    private var playback: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var video: AVPlayerLayer?
    private var shouldPlay = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityElement(false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(syncVisibility), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video?.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(syncVisibility),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        syncVisibility()
    }

    @objc private func syncVisibility() {
        guard shouldPlay, window?.occlusionState.contains(.visible) == true,
            !ProcessInfo.processInfo.isLowPowerModeEnabled
        else {
            playback?.pause()
            return
        }
        playback?.play()
    }

    func configure(night: Bool, active: Bool) {
        shouldPlay = active
        if night != self.night {
            releasePlayback()
            self.night = night
            guard let url = OceanArt.resource(night ? "Night" : "Dawn", "mp4") else { return }
            #if !GALLERY
            let player = AVQueuePlayer()
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            let template = AVPlayerItem(url: url)
            looper = AVPlayerLooper(player: player, templateItem: template)
            playback = player
            let drawing = AVPlayerLayer(player: player)
            drawing.videoGravity = .resizeAspectFill
            drawing.backgroundColor = NSColor.clear.cgColor
            layer?.addSublayer(drawing)
            video = drawing
            #endif
            needsLayout = true
        }
        syncVisibility()
    }

    func releasePlayback() {
        playback?.pause()
        looper?.disableLooping()
        looper = nil
        video?.removeFromSuperlayer()
        video = nil
        playback?.removeAllItems()
        playback = nil
    }
}

/// The in-window surface and the dedicated confirmation sheet share one
/// lighting model. In the main pane, it samples its actual part of the horizon.
struct OceanGlass: View {
    var layout: StageLayout? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack {
            if opaque || contrast == .increased {
                Color.card
            } else {
                if let layout {
                    WaterPlate(diffuse: true).frame(width: layout.size.width, height: layout.size.height)
                        .offset(
                            x: layout.edge + layout.width / 2 - layout.size.width / 2,
                            y: layout.size.height / 2 - layout.top - layout.height / 2
                        )
                        .frame(width: layout.width, height: layout.height)
                        .saturation(scheme == .dark ? 1.0 : 1.06)
                } else {
                    WaterPlate(diffuse: true)
                }
                if scheme == .dark {
                    LinearGradient(
                        colors: [Color(hex: 0x111a36).opacity(0.80), Color(hex: 0x091429).opacity(0.74)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.58), location: 0),
                            .init(color: Color(hex: 0xf1fbff).opacity(0.64), location: 0.52),
                            .init(color: Color(hex: 0xe9f6ff).opacity(0.72), location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                if layout == nil { Color.card.opacity(0.42) }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
