import SwiftUI
import TideCore

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static func adaptive(_ day: UInt32, _ night: UInt32) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let h = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
                return NSColor(
                    srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255,
                    blue: CGFloat(h & 255) / 255, alpha: 1)
            })
    }

    static let canvas = adaptive(0xf4eefc, 0x1f1934)
    static let card = adaptive(0xfffdfb, 0x302944)
    static let soft = adaptive(0xeae5f6, 0x42395f)
    static let line = adaptive(0xaca0ca, 0x8279ad)
    static let ink = adaptive(0x282043, 0xfbf7ff)
    static let muted = adaptive(0x625873, 0xccc3e2)
    static let headerInk = adaptive(0x362455, 0xfff7ff)
    static let violet = adaptive(0x6042d9, 0x734ee0)
    static let ocean = adaptive(0x5935c5, 0xc3b3ff)
    static let lagoon = adaptive(0x006657, 0x71e0c4)
    static let amber = adaptive(0x8b4614, 0xffc789)
    static let iris = adaptive(0x6143b2, 0xd1bcff)
    static let coral = adaptive(0xa52f5c, 0xff9fb6)
    static let plot: [Color] = [
        0x7661ed, 0xe58d65, 0xbd73d8, 0x389d95,
        0xe07299, 0x6383da, 0x8d7fba, 0x8d88ab,
    ].map(Color.init(hex:))
}

enum Format {
    static func size(_ bytes: UInt64, digits: Int = 1) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB", "EB"]
        var index = 0
        var value = Double(bytes)
        while value >= 1000 && index < units.count - 1 {
            value /= 1000
            index += 1
        }
        return value.formatted(.number.precision(.fractionLength(0...(index == 0 ? 0 : digits)))) + " "
            + units[index]
    }

    static func age(_ seconds: Int64) -> String {
        guard seconds > 0 else { return "Unknown age" }
        let diff = Date().timeIntervalSince1970 - Double(seconds)
        guard diff >= 0 else { return "Future date" }
        let days = Int(diff / 86400)
        return days == 0 ? "Today" : days == 1 ? "Yesterday" : "\(days) days ago"
    }
}

struct ToolKind {
    var title: String
    var symbol: String
    var color: Color
    var impact: String
    init(_ kind: String) {
        (title, symbol, color, impact) =
            switch kind {
            case "xcodeBuild":
                (
                    "Xcode build", "hammer.fill", .ocean,
                    "Build products may contain unique executables or artifacts."
                )
            case "xcodeModules":
                (
                    "Xcode modules", "square.stack.3d.up.fill", .ocean,
                    "Xcode reuses these compiled modules across projects."
                )
            case "cargoRelease":
                (
                    "Cargo release", "shippingbox.fill", .amber,
                    "May contain a release binary that hasn’t been copied elsewhere."
                )
            case "cargoDeps":
                (
                    "Cargo dependencies", "gearshape.fill", .amber,
                    "These outputs may share files with incremental sessions."
                )
            case "maven": ("Maven", "cube.fill", .coral, "May include user-generated artifacts and packages.")
            case "cargo":
                (
                    "Cargo incremental", "gearshape.2.fill", .amber,
                    "Your next changed Rust build may take longer."
                )
            case "xcode":
                (
                    "Xcode index", "hammer.fill", .ocean,
                    "An unchanged build may leave the index missing. Full navigation can require a clean rebuild."
                )
            case "node":
                (
                    "Node modules", "shippingbox.fill", .lagoon,
                    "May contain local changes or dependencies that need downloading."
                )
            case "swift":
                ("Swift build", "swift", .coral, "May include package checkouts and local build products.")
            case "gradle": ("Gradle", "square.stack.3d.up.fill", .iris, "May be shared across builds.")
            case "pythonBytecode":
                (
                    "Python bytecode", "terminal.fill", .lagoon,
                    "CPython may recreate this bytecode on a later import. The source files stay in place."
                )
            case "python":
                (
                    "Python", "terminal.fill", .ocean,
                    "Inspect the environment or cache in Finder. It may contain data that can’t be regenerated."
                )
            default:
                (
                    "Build output", "wrench.and.screwdriver.fill", .iris,
                    "May contain executables or shared build products."
                )
            }
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.79 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.976 : 1)
            .animation(reduce ? nil : .snappy(duration: 0.16), value: configuration.isPressed)
    }
}

struct PillButton: ButtonStyle {
    var tint = Color.violet
    var foreground = Color.white
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 20)
            .frame(height: 40)
            .foregroundStyle(foreground)
            .background(
                tint,
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8))
            .contentShape(Capsule())
            .shadow(color: tint.opacity(0.15), radius: 5, y: 2)
            .scaleEffect(configuration.isPressed && !reduce ? 0.96 : 1)
            .opacity(!enabled ? 0.43 : configuration.isPressed ? 0.81 : 1)
            .animation(reduce ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct TileIcon: View {
    let symbol: String
    var tint: Color = .ocean
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.115), in: RoundedRectangle(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

struct Tag: View {
    let text: String
    var symbol: String?
    var tint: Color = .muted
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(tint.opacity(0.105), in: Capsule())
        .fixedSize()
    }
}

struct SectionTitle<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions
    init(_ title: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.actions = actions()
    }
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 18, weight: .bold, design: .rounded)).lineLimit(1).truncationMode(
                .middle
            )
            .accessibilityAddTraits(.isHeader)
            Spacer()
            actions
        }
        .foregroundStyle(Color.ink)
    }
}

extension View {
    func surface(_ radius: CGFloat = 18, interactive: Bool = false) -> some View {
        background(Color.card.opacity(0.22), in: RoundedRectangle(cornerRadius: radius))
    }
    func captionStyle() -> some View {
        font(.system(size: 12.5)).foregroundStyle(Color.muted)
    }
    func actionStyle() -> some View {
        font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ocean).buttonStyle(PressStyle())
    }
}

struct Note: View {
    var symbol = "info.circle"
    var text: String
    var tint: Color = .muted
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.font(.system(size: 12.5)).foregroundStyle(tint).lineSpacing(2)
    }
}

struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override var mouseDownCanMoveWindow: Bool { true }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
