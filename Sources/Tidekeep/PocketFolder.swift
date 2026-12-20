import SwiftUI

/// A two-piece folder. The paper lifts and the front opens about its lower
/// edge as the pointer enters a row. Names and chart colors use scan order.
struct PocketFolder: View {
    let tint: Color
    var open = false
    var side: CGFloat = 36
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var lifted: Bool { open && !reduce }

    var body: some View {
        ZStack {
            PocketBack().fill(tint)
            PocketBack().fill(Color(hex: 0x2a1550).opacity(0.21))
                .overlay(PocketBack().stroke(Color(hex: 0x301551).opacity(0.32), lineWidth: 0.9))
            RoundedRectangle(cornerRadius: 2.6).fill(Color(hex: 0xfffaef))
                .frame(width: 27, height: 18)
                .rotationEffect(.degrees(lifted ? -8 : 0)).offset(y: lifted ? -5 : 2)
            RoundedRectangle(cornerRadius: 4.4, style: .continuous)
                .fill(tint)
                .overlay(alignment: .topLeading) {
                    Capsule().fill(.white.opacity(0.44)).frame(width: 10, height: 1.4)
                        .padding(.top, 3.4).padding(.leading, 3.8)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 4.4, style: .continuous).strokeBorder(
                        Color(hex: 0x301548).opacity(0.29), lineWidth: 0.85)
                )
                .frame(width: 34, height: 19.5)
                .scaleEffect(x: lifted ? 1.045 : 1, y: lifted ? 0.80 : 1, anchor: .bottom)
                .offset(y: 5.0)
        }
        .frame(width: 36, height: 32)
        .scaleEffect(side / 36)
        .rotationEffect(.degrees(lifted ? -3 : 0))
        .frame(width: side, height: side)
        .animation(reduce ? nil : .spring(duration: 0.36, bounce: 0.18), value: open)
        .accessibilityHidden(true)
    }
}
private struct PocketBack: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 1.6, y: 25))
        p.addLine(to: CGPoint(x: 1.6, y: 6))
        p.addQuadCurve(to: CGPoint(x: 6, y: 1.75), control: CGPoint(x: 1.6, y: 1.75))
        p.addLine(to: CGPoint(x: 11, y: 1.75))
        p.addCurve(
            to: CGPoint(x: 20, y: 5.5), control1: CGPoint(x: 15, y: 1.75), control2: CGPoint(x: 15, y: 5.5))
        p.addLine(to: CGPoint(x: 30, y: 5.5))
        p.addQuadCurve(to: CGPoint(x: 34.3, y: 10), control: CGPoint(x: 34.3, y: 5.5))
        p.addLine(to: CGPoint(x: 34.3, y: 25))
        p.closeSubpath()
        return p
    }
}

/// Keep the illustration subordinate to the explanation and the next action.
struct EmptyIsland: View {
    let symbol: String
    @State private var entered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ZStack {
            Canvas { context, _ in
                CoastArt(size: CoastArt.bounds, night: scheme == .dark).island { mark in
                    let path = Path(mark.path)
                    context.opacity = mark.alpha
                    if let fill = mark.fill { context.fill(path, with: .color(Color(hex: fill))) }
                    if let line = mark.line {
                        context.stroke(
                            path, with: .color(Color(hex: line)),
                            style: StrokeStyle(lineWidth: mark.width, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            ZStack {
                PocketFolder(tint: Color(hex: 0x7357e4), side: 59)
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .offset(y: 8)
            }
            .rotationEffect(.degrees(reduce || entered ? 5 : -5))
            .offset(x: 14, y: reduce || entered ? 0 : -15)
            .opacity(reduce || entered ? 1 : 0)
            .animation(reduce ? nil : .spring(duration: 0.55, bounce: 0.25), value: entered)
        }
        .frame(width: 188, height: 112)
        .onAppear { entered = true }
        .accessibilityHidden(true)
    }
}
