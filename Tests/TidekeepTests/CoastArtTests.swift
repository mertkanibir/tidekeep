import AppKit
import CoreGraphics
import Foundation
import QuartzCore
import Testing

@testable import Tidekeep

/// Exercise the same scene clock and vector geometry as production. All pixels
/// are rendered offscreen. The tests run without a file grant or a video player.
/// Keep AppKit layer creation and bitmap comparisons in separate phases.
/// Concurrent initialization can change edge antialiasing between identical draws.
@Suite(.serialized) struct CoastArtTests {
    @Test func hiddenOrPausedTimeDoesNotAdvanceTheWater() {
        var clock = CoastClock()
        #expect(clock.time(at: 120) == 0)
        clock.setPlaying(true, at: 500)
        clock.setPlaying(true, at: 503)
        #expect(clock.time(at: 505) == 5)
        clock.setPlaying(false, at: 505)
        clock.setPlaying(false, at: 510)
        #expect(clock.time(at: 9612) == 5)
        clock.setPlaying(true, at: 9700)
        #expect(clock.time(at: 9700) == 5)
        #expect(clock.time(at: 9702) == 7)
        clock.setPlaying(false, at: 9702)
        #expect(!clock.running && clock.elapsed == 7)
    }

    private func bytes(_ art: CoastArt) throws -> Data {
        let width = Int(art.size.width)
        let height = Int(art.size.height)
        let ctx = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        art.draw(in: ctx)
        return try withExtendedLifetime(ctx) { Data(bytes: try #require(ctx.data), count: width * height * 4) }
    }
    /// Compare all vector coordinates and paint properties before checking
    /// pixels. This catches subpixel errors even when raster results coincide.
    private func identical(_ lhs: CoastArt, _ rhs: CoastArt) -> Bool {
        var a: [CoastArt.Mark] = []
        var b: [CoastArt.Mark] = []
        lhs.trace { a.append($0) }
        rhs.trace { b.append($0) }
        return !a.isEmpty && a.count == b.count
            && zip(a, b).allSatisfy { first, last in
                first.path == last.path && first.fill == last.fill && first.line == last.line
                    && first.width == last.width && first.alpha == last.alpha
            }
    }

    @Test(arguments: [true, false]) func aFullCycleIsContinuousInBothLayouts(night: Bool) throws {
        let size = CGSize(width: 312, height: 208)
        for reveal: CGFloat in [0, 1] {
            func render(_ time: Double) throws -> Data {
                try bytes(CoastArt(size: size, seconds: time, reveal: reveal, night: night))
            }
            let first = try render(0)
            let seam = try render(CoastArt.period)
            let wave = try render(0.5)
            #expect(
                identical(
                    CoastArt(size: size, seconds: 0, reveal: reveal, night: night),
                    CoastArt(size: size, seconds: CoastArt.period, reveal: reveal, night: night)))
            #expect(first == seam)
            #expect(first != wave)
            let nextWave = try render(CoastArt.period + 0.5)
            #expect(wave == nextWave)
            // Check the frame immediately before the join as well as the exact
            // endpoint. An accidental jump elsewhere in the cycle won't pass
            // just because the clock wraps at the start.
            let last = try render(CoastArt.period - 1.0 / 60)
            let next = try render(1.0 / 60)
            func change(_ from: Data, _ to: Data) -> Int {
                zip(from, to).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            }
            let closing = change(last, first)
            let opening = change(first, next)
            #expect(closing > 0 && opening > 0)
            #expect(closing < opening * 2 && opening < closing * 2)
        }
    }

    @Test func colorsAndCameraRespondToTheWorkspace() throws {
        let size = CGSize(width: 300, height: 200)
        let day = try bytes(CoastArt(size: size))
        let night = try bytes(CoastArt(size: size, night: true))
        let middle = try bytes(CoastArt(size: size, reveal: 0.5))
        let open = try bytes(CoastArt(size: size, reveal: 1))
        #expect(day != night && day != middle && middle != open && open != day)
        let left = CoastArt(size: size, reveal: -0.1)
        #expect(identical(CoastArt(size: size), left))
        #expect(day == (try bytes(left)))
        let right = CoastArt(size: size, reveal: 1.2)
        #expect(identical(CoastArt(size: size, reveal: 1), right))
        #expect(open == (try bytes(right)))
    }

    @Test func everyTrackPreservesBezierCommandsInOrder() {
        func topology(_ path: CGPath) -> [Int] {
            var sequence = [Int]()
            path.applyWithBlock { item in sequence.append(Int(item.pointee.type.rawValue)) }
            return sequence
        }
        for night in [false, true] {
            for amount: CGFloat in [0, 1] {
                let camera = CoastCamera(
                    size: CGSize(width: 1176, height: 784), split: 0.43, reveal: amount, night: night)
                let expected = camera.frame(at: 0).map { topology($0.path) }
                let frames = camera.keyframes()
                #expect(frames.count == 193)
                let firstMismatch = frames.firstIndex { frame in frame.map { topology($0.path) } != expected }
                #expect(firstMismatch == nil)
            }
        }
    }

    @MainActor @Test func theLiveRendererActuallyDrawsAnUprightScene() throws {
        let size = CGSize(width: 622, height: 350)
        let layerHost = CoastLayerView(frame: CGRect(origin: .zero, size: size))
        let camera = CoastCamera(size: size, split: 0.43, reveal: 0, night: false)
        layerHost.present(camera, playing: false)
        layerHost.layoutSubtreeIfNeeded()
        let layer = try #require(layerHost.layer)
        let ctx = try #require(
            CGContext(
                data: nil, width: 622, height: 350, bitsPerComponent: 8,
                bytesPerRow: 622 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        layer.render(in: ctx)
        let raw = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        // In Core Graphics bitmap row zero is the top of the unflipped view.
        let top = 4 * (5 * 622 + 12)
        let bottom = 4 * (340 * 622 + 15)
        #expect(raw[top] > 220 && raw[top + 1] > 175 && raw[top + 2] > 210 && raw[top + 3] == 255)
        #expect(raw[bottom] < 150 && raw[bottom + 2] > 160 && raw[bottom + 3] == 255)
        layerHost.reset()
    }

    @MainActor @Test func liveTracksPauseResumeAndReleaseTogether() async throws {
        let size = CGSize(width: 1176, height: 784)
        let view = CoastLayerView(frame: CGRect(origin: .zero, size: size))
        let camera = CoastCamera(size: size, split: 0.43, reveal: 0, night: false)
        view.present(camera, playing: true)
        view.present(camera, playing: false)
        #expect(!view.installed)
        let opened = CoastCamera(size: size, split: 0.43, reveal: 1, night: true)
        view.present(opened, playing: true)
        for _ in 0..<200 {
            if view.installed { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(view.installed)
        let scene = try #require(view.layer?.sublayers?.first)
        let shapes = try #require(scene.sublayers)
        #expect(shapes.count == opened.frame(at: 0).count)
        #expect(shapes.contains { layer in layer.animation(forKey: "path") != nil })
        view.present(opened, playing: false)
        #expect(shapes.allSatisfy { ($0.animationKeys() ?? []).isEmpty })
        #expect(!view.installed)
        view.reset()
    }

    @Test func celestialDisksStayRoundInPortraitAndLandscape() throws {
        for size in [
            CGSize(width: 970, height: 1130), CGSize(width: 1176, height: 784),
            CGSize(width: 1728, height: 930), CGSize(width: 343, height: 118),
        ] {
            for night in [false, true] {
                let scene = CoastArt(size: size, seconds: 1.75, night: night)
                var disk: CGRect?
                scene.trace { mark in
                    if mark.fill == (night ? 0xffe8b8 : 0xfffdf6) { disk = mark.path.boundingBoxOfPath }
                }
                let bounds = try #require(disk)
                let width = bounds.width * size.width / CoastArt.bounds.width
                let height = bounds.height * size.height / CoastArt.bounds.height
                #expect(abs(width - height) < 0.005)
            }
        }
    }

    @Test func everyPathStaysFiniteWhenTheWindowChanges() {
        var valid = true
        var painted = 0
        for size in [
            CGSize(width: 970, height: 650), CGSize(width: 1176, height: 784),
            CGSize(width: 1920, height: 760), CGSize(width: 970, height: 1250),
            CGSize(width: 148, height: 88),
        ] {
            for n in 0...24 {
                let fraction = CGFloat(n) / 24
                let split = size.width < 970 ? 0.42 : StageLayout(size: size, open: true).left / size.width
                let art = CoastArt(
                    size: size, seconds: Double(n) * 0.953, reveal: fraction, split: split, night: n % 2 == 0)
                art.trace { mark in
                    let frame = mark.path.boundingBox
                    if !frame.width.isFinite || !frame.height.isFinite || !frame.origin.x.isFinite
                        || !frame.origin.y.isFinite || !(0...1).contains(mark.alpha) || mark.width <= 0
                    {
                        valid = false
                    }
                    painted += 1
                }
            }
        }
        #expect(valid && painted > 5_000)
    }
}
