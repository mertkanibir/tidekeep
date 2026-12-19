import AVFoundation
import CoreImage
import SwiftUI

/// One physical scene at the window level survives changes to both the
/// selected folder and the current tool. Assets are always local.
enum OceanArt {
    static let dawn = image("Dawn")
    static let midnight = image("Night")
    static let lens = image("Lens")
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
            WaterPlate()
            if animate && !reduce {
                OceanPlayback(night: scheme == .dark, active: phase == .active)
            }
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
    #if GALLERY
    private var sampler: AVAssetImageGenerator?
    private let captured = CALayer()
    #endif

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video?.frame = bounds
        #if GALLERY
        captured.frame = bounds
        #endif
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
            #if GALLERY
            if CommandLine.arguments.contains("--tour") {
                sampler = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                sampler?.requestedTimeToleranceAfter = .zero
                sampler?.requestedTimeToleranceBefore = .zero
                captured.contentsGravity = .resizeAspectFill
                layer?.addSublayer(captured)
            }
            #else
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

    #if GALLERY
    func renderSampleTime(_ seconds: Double) {
        let time = CMTime(value: Int64(seconds * 24) % 288, timescale: 24)
        if let image = try? sampler?.copyCGImage(at: time, actualTime: nil) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            captured.contents = image
            CATransaction.commit()
        }
    }
    #endif

    func releasePlayback() {
        playback?.pause()
        looper?.disableLooping()
        looper = nil
        video?.removeFromSuperlayer()
        video = nil
        playback?.removeAllItems()
        playback = nil
        #if GALLERY
        captured.removeFromSuperlayer()
        captured.contents = nil
        sampler = nil
        #endif
    }
}
