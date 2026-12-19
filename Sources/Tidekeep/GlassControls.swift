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
