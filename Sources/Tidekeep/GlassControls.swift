import SwiftUI

struct TideSwitch<Value: Hashable>: View {
    let label: String
    let choices: [Value]
    @Binding var value: Value
    let title: (Value) -> String
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme

    init(_ label: String, choices: [Value], value: Binding<Value>, title: @escaping (Value) -> String) {
        self.label = label
        self.choices = choices
        _value = value
        self.title = title
    }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { item in
                let chosen = item == value
                Button {
                    value = item
                } label: {
                    Text(title(item)).font(.system(size: 12.5, weight: chosen ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundStyle(chosen ? Color.ink : Color.muted)
                        .padding(.horizontal, 13).frame(height: 28)
                        .contentShape(Capsule())
                        .background {
                            if chosen {
                                Capsule().fill(scheme == .dark ? .white.opacity(0.17) : .white.opacity(0.91))
                                    .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "tab", in: selection)
                            }
                        }
                }.buttonStyle(PressStyle()).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(3).background(Color.ink.opacity(0.078), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.19)))
        .animation(reduce ? nil : .spring(duration: 0.31, bounce: 0.10), value: value)
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }
}

struct TideMenu<Value: Hashable>: View {
    let label: String
    let choices: [Value]
    @Binding var value: Value
    let title: (Value) -> String
    var enabled: (Value) -> Bool = { _ in true }

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { item in
                Button {
                    value = item
                } label: {
                    if item == value { Label(title(item), systemImage: "checkmark") } else { Text(title(item)) }
                }.disabled(!enabled(item))
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(value)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink)
                .padding(.horizontal, 13).frame(height: 34)
                .background(Color.card.opacity(0.46), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.24)))
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(PressStyle())
        .fixedSize()
        .accessibilityLabel(label).accessibilityValue(title(value))
    }
}

/// Secondary controls keep the same shape and press feedback throughout the workspace.
struct GlassPill: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.88)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 15).frame(height: 35)
            .background(Color.card.opacity(configuration.isPressed ? 0.8 : 0.46), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.44)
            .scaleEffect(configuration.isPressed && !reduce ? 0.96 : 1)
            .animation(reduce ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct AppearancePicker: View {
    @Binding var selection: Appearance
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var cursor
    var body: some View {
        HStack(spacing: 16) {
            ForEach(Appearance.allCases, id: \.self) { option in
                let chosen = option == selection
                Button {
                    selection = option
                } label: {
                    VStack(spacing: 9) {
                        ZStack {
                            if option != .dark { scene(.light) }
                            if option != .light {
                                scene(.dark)
                                    .mask {
                                        GeometryReader { geo in
                                            Rectangle().offset(x: option == .automatic ? geo.size.width / 2 : 0)
                                        }
                                    }
                            }
                        }
                        .frame(height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(3)
                        .overlay {
                            if chosen {
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .strokeBorder(Color.ocean, lineWidth: 2.5)
                                    .matchedGeometryEffect(id: "selected", in: cursor)
                            }
                        }
                        HStack(spacing: 5) {
                            if chosen { Image(systemName: "checkmark.circle.fill") }
                            Text(option.rawValue)
                        }.font(.system(size: 13, weight: chosen ? .semibold : .medium))
                            .foregroundStyle(chosen ? Color.ocean : Color.ink)
                    }
                }.buttonStyle(PressStyle()).accessibilityLabel(option.rawValue)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Appearance")
        .animation(reduce ? nil : .spring(duration: 0.39, bounce: 0.09), value: selection)
    }
    private func scene(_ scheme: ColorScheme) -> some View {
        ZStack {
            WaterPlate().environment(\.colorScheme, scheme)
            Image(nsImage: scheme == .dark ? OceanArt.moon : OceanArt.lens)
                .resizable().scaledToFit().frame(width: 67, height: 67)
                .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
        }.accessibilityHidden(true)
    }
}
