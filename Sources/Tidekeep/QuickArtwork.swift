import SwiftUI

/// Small, scalable illustrations for the three entry points.
/// Component motion responds to the card's hover state and Reduce Motion.
struct QuickArtwork: View {
    enum Subject { case downloads, xcode, sample }
    let subject: Subject
    let raised: Bool

    var body: some View {
        ZStack {
            switch subject {
            case .downloads: folder
            case .xcode: blueprint
            case .sample: island
            }
        }.frame(width: 64, height: 55)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    private var folder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x1768bc))
                .frame(width: 24, height: 14).offset(x: -14, y: -15)
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x1d82d8))
                .frame(width: 52, height: 35).offset(y: 1)
            RoundedRectangle(cornerRadius: 4)
                .fill(
                    LinearGradient(colors: [.white, Color(hex: 0xcee7ff)], startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 43, height: 30)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule().fill(Color(hex: 0x83bffa)).frame(width: 20, height: 2.4)
                        Capsule().fill(Color(hex: 0xafd5ff)).frame(width: 32, height: 2.4)
                    }.padding(5)
                }
                .rotationEffect(.degrees(raised ? -11 : -5))
                .offset(y: raised ? -10 : -4)
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x62ceff), Color(hex: 0x1682e4)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.5), lineWidth: 0.8))
                .frame(width: 53, height: 30)
                .overlay {
                    Image(systemName: "arrow.down").font(.system(size: 16, weight: .bold)).foregroundStyle(
                        .white)
                }
                .rotation3DEffect(.degrees(raised ? -32 : -12), axis: (1, 0, 0), anchor: .bottom)
                .offset(y: 6)
        }
        .shadow(color: Color(hex: 0x1777d6).opacity(0.16), radius: 3, y: 3)
    }

    private var blueprint: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0xaf92ff), Color(hex: 0x6446cb)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
                .frame(width: 46, height: 45)
                .overlay {
                    Canvas { c, size in
                        var grid = Path()
                        for n in stride(from: 4.0, to: size.width, by: 6.0) {
                            grid.move(to: CGPoint(x: n, y: 0))
                            grid.addLine(to: CGPoint(x: n, y: size.height))
                            grid.move(to: CGPoint(x: 0, y: n))
                            grid.addLine(to: CGPoint(x: size.width, y: n))
                        }
                        c.stroke(grid, with: .color(.white.opacity(0.27)), lineWidth: 0.5)
                        c.stroke(
                            Path(ellipseIn: CGRect(x: 9, y: 9, width: 27, height: 27)),
                            with: .color(.white.opacity(0.65)), lineWidth: 0.8)
                    }.clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .rotationEffect(.degrees(raised ? -15 : -8)).offset(x: -4)
            Image(systemName: "hammer.fill").font(.system(size: 39, weight: .semibold))
                .foregroundStyle(
                    .linearGradient(
                        colors: [.white, Color(hex: 0xcdddfd)], startPoint: .top, endPoint: .bottom)
                )
                .shadow(color: Color(hex: 0x1e215b).opacity(0.55), radius: 1.8, y: 2)
                .rotationEffect(.degrees(raised ? -20 : 9), anchor: .bottomLeading)
                .offset(x: 6, y: 1)
        }.shadow(color: Color(hex: 0x654cca).opacity(0.13), radius: 4, y: 3)
    }

    private var island: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [Color(hex: 0xffc568), Color(hex: 0xff7052)], startPoint: .top, endPoint: .bottom)
            )
            .frame(width: 26, height: 26).offset(x: 11, y: raised ? -13 : -7)
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 29))
                    path.addLine(to: CGPoint(x: 21, y: 1))
                    path.addLine(to: CGPoint(x: 21, y: 29))
                    path.closeSubpath()
                }.fill(
                    .linearGradient(
                        colors: [Color(hex: 0x39dbd0), Color(hex: 0x087993)], startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                Path { path in
                    path.move(to: CGPoint(x: 24, y: 7))
                    path.addLine(to: CGPoint(x: 38, y: 29))
                    path.addLine(to: CGPoint(x: 24, y: 29))
                    path.closeSubpath()
                }.fill(Color(hex: 0x1e648a))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 32))
                    path.addLine(to: CGPoint(x: 42, y: 32))
                    path.addLine(to: CGPoint(x: 34, y: 40))
                    path.addLine(to: CGPoint(x: 6, y: 40))
                    path.closeSubpath()
                }.fill(Color(hex: 0x084461))
            }.frame(width: 42, height: 40).offset(x: raised ? 2 : -4, y: raised ? -3 : 0)
                .rotationEffect(.degrees(raised ? 4 : -3))
            Canvas { c, size in
                for index in 0..<2 {
                    let y = 43 + CGFloat(index) * 5
                    var wave = Path()
                    wave.move(to: CGPoint(x: 5, y: y))
                    wave.addCurve(
                        to: CGPoint(x: 59, y: y - 2), control1: CGPoint(x: 24, y: y - 7),
                        control2: CGPoint(x: 33, y: y + 6))
                    c.stroke(
                        wave, with: .color(index == 0 ? Color(hex: 0x13c6bc) : Color(hex: 0x0b8bb2)),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
        }.shadow(color: Color(hex: 0x057778).opacity(0.12), radius: 4, y: 3)
    }
}
