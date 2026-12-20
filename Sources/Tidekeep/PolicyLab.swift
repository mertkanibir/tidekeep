import SwiftUI
import TideCore

extension ReviewRequirement {
    fileprivate var label: String {
        switch self {
        case .root: "Original folder access"
        case .containment: "Inside the chosen folder"
        case .layout: "Supported cache layout"
        case .complete: "Complete scan"
        case .unprotected: "Outside protected paths"
        case .quiet: "Quiet for 14 days"
        case .approved: "Explicitly approved"
        case .disjoint: "No overlapping targets"
        case .current: "Current approval"
        case .identity: "Same folder identity"
        case .inventory: "Unchanged inventory"
        case .intent: "Intent saved locally"
        }
    }

    fileprivate var explanation: String {
        switch self {
        case .root: "The original location is unavailable or no longer matches."
        case .containment: "The path left the folder or volume you selected."
        case .layout: "This layout has no approved cleanup rule."
        case .complete: "Part of the folder could not be checked."
        case .unprotected: "This cache or one of its parents is pinned."
        case .quiet: "A recent write makes this cache ineligible."
        case .approved: "This cache was never approved for this batch."
        case .disjoint: "A target appears twice or overlaps another one."
        case .current: "The selection changed or the approval expired."
        case .identity: "The same name points to a different folder."
        case .inventory: "A build changed the cache after review."
        case .intent: "The receipt couldn’t be saved or work was stopped."
        }
    }
}

/// An isolated illustration of the scalar decision. There is deliberately no
/// access to the scan, a real approval, the pin store or the move executor.
struct PolicyLab: View {
    let close: () -> Void
    @State private var missing: Set<ReviewRequirement> = [.inventory]
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var mask: UInt16 { ReviewRequirement.evidence { !missing.contains($0) } }
    private var failure: ReviewRequirement? {
        ReviewRequirement(rawValue: Int(ReviewGate.firstBlocker(mask)) - 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Decision simulator").font(.system(size: 30, weight: .bold, design: .rounded)).tracking(
                    -0.6
                )
                .accessibilityAddTraits(.isHeader)
                Tag(text: "Example", symbol: "flask", tint: .iris)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.muted)
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close")
            }
            Text(
                "Toggle a condition to see the first reason Tidekeep would stop. Nothing here can change a file or your actual review."
            )
            .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            HStack(spacing: 14) {
                TileIcon(
                    symbol: failure == nil ? "checkmark.shield.fill" : "hand.raised.fill",
                    tint: failure == nil ? .lagoon : .amber, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(failure == nil ? "Ready for final checks" : "Move blocked").font(.headline)
                    Text(failure?.explanation ?? "The folder still has to pass its final filesystem check.")
                        .captionStyle()
                }
                Spacer()
                Text(String(format: "0x%04X", mask)).font(
                    .system(size: 14, weight: .semibold, design: .monospaced)
                )
                .foregroundStyle(Color.muted).help("The evidence word passed to Rust")
            }
            .padding(15).background(Color.card.opacity(0.42), in: RoundedRectangle(cornerRadius: 17))
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                Button("Everything matches") { missing.removeAll() }
                Button("A rebuild started") { missing = [.inventory] }
                Button("Pinned and changed") { missing = [.unprotected, .inventory] }
            }
            .buttonStyle(GlassPill())
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(ReviewRequirement.allCases) { requirement in
                    let absent = missing.contains(requirement)
                    Button {
                        if absent { missing.remove(requirement) } else { missing.insert(requirement) }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: absent ? "xmark.circle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(absent ? Color.coral : Color.lagoon)
                                .contentTransition(.symbolEffect(.replace))
                            Text(requirement.label).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(String(format: "%02d", requirement.id + 1))
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
                        }.padding(.horizontal, 10).frame(height: 34)
                            .background(
                                (absent ? Color.coral.opacity(0.09) : Color.soft.opacity(0.48)),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay {
                                if failure == requirement {
                                    RoundedRectangle(cornerRadius: 8).strokeBorder(Color.coral, lineWidth: 1.2)
                                }
                            }
                    }.buttonStyle(PressStyle())
                        .accessibilityLabel(requirement.label)
                        .accessibilityValue(absent ? "Missing" : "Satisfied")
                        .help(requirement.explanation)
                }
            }
            Note(
                symbol: "function",
                text:
                    "The same Rust function checks these twelve inputs in the app. The separate Rattle research model describes the decision. It does not verify filesystem operations."
            )
        }
        .padding(27).frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduce ? nil : .snappy(duration: 0.22), value: mask)
    }
}
