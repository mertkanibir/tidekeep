import SwiftUI
import TideCore

/// This detailed context lives only in the current UI session. SQLite receives
/// the redacted CleanupReceipt, never these paths.
struct ReviewResult {
    struct Row: Identifiable {
        var id: Int
        let item: Candidate
        let state: CleanupState
        let detail: String
        let observed: Candidate?
    }
    let simulated: Bool
    let root: String
    let rows: [Row]
    var moved: Int { rows.count { $0.state == .moved } }
    var success: Bool { moved == rows.count }
    var allocation: UInt64 { rows.filter { $0.state == .moved }.reduce(0) { $0 + $1.item.bytes } }

    init(
        root: String, selection: [Candidate], after: ScanReport?, receipt: CleanupReceipt?, simulated: Bool,
        simulateChange: Bool = false
    ) {
        self.simulated = simulated
        self.root = root
        let current = Dictionary(grouping: after?.candidates ?? [], by: \.path)
        self.rows = selection.enumerated().map { index, candidate in
            let observed = current[candidate.path]?.first
            if simulated {
                let detail =
                    simulateChange
                    ? (observed == candidate
                        ? "Unchanged. Select again to review." : "A simulated build updated this cache.")
                    : "Simulated move. No real files changed."
                return Row(
                    id: index, item: candidate, state: simulateChange ? .skipped : .moved, detail: detail,
                    observed: observed)
            }
            guard let receipt, receipt.items.indices.contains(index), receipt.items[index].id == index else {
                return Row(
                    id: index, item: candidate, state: .uncertain,
                    detail: "Check the original folder and Trash.", observed: observed)
            }
            let event = receipt.items[index]
            return Row(id: index, item: candidate, state: event.state, detail: event.detail, observed: observed)
        }
    }
}

struct ReviewResultView: View {
    let model: Workspace
    let result: ReviewResult
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var entered = false

    var body: some View {
        let color: Color = result.success ? .lagoon : .amber
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(color.opacity(0.10))
                    Circle().trim(from: 0, to: entered || reduce ? 1 : 0)
                        .stroke(color, lineWidth: 2.3).rotationEffect(.degrees(-90))
                    Image(systemName: result.success ? "checkmark" : "exclamationmark")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(color).scaleEffect(entered || reduce ? 1 : 0.1)
                }.frame(width: 49, height: 49).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.title3.bold())
                    Text(subtitle).captionStyle().fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if model.report != nil {
                    Button("Back to caches") { model.navigate(.caches) }.actionStyle()
                }
                Button {
                    model.dismissResult()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Color.muted)
                }.buttonStyle(.plain).help("Dismiss temporary paths").accessibilityLabel(
                    "Dismiss temporary paths")
            }
            ForEach(result.rows) { row in
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(row.item.project).font(.headline)
                        Spacer()
                        Text(Format.size(row.item.bytes)).fontWeight(.medium).monospacedDigit()
                        Tag(text: row.state.rawValue.capitalized, tint: row.state == .moved ? .lagoon : .amber)
                    }
                    Text(result.root + "/" + row.item.path).font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(row.detail).fontWeight(.medium)
                    if let now = row.observed, row.item != now {
                        Text(comparison(row.item, now)).captionStyle()
                    }
                }
            }
            if !result.simulated {
                Note(
                    symbol: "lock.fill",
                    text: "Dismiss these temporary paths when finished. Saved receipts omit them.")
            }
        }.padding(21).surface()
            .onAppear {
                withAnimation(reduce ? nil : .spring(duration: 0.55, bounce: 0.18)) { entered = true }
            }
    }

    private var title: String {
        let prefix = result.simulated ? "Sample · " : ""
        if result.rows.contains(where: { $0.state == .uncertain }) { return prefix + "Check the outcome" }
        if result.moved == 0 { return prefix + "No folders moved" }
        return prefix + "\(result.moved) of \(result.rows.count) moved to Trash"
    }

    private var subtitle: String {
        if result.simulated { return "This simulation didn’t access any real files." }
        if result.rows.contains(where: { $0.state == .uncertain }) {
            return "Check the original locations and Trash before retrying."
        }
        if !result.success { return "Approval cleared. Review a fresh selection before continuing." }
        return "\(Format.size(result.allocation)) estimated allocation. Items in Trash still use space."
    }

    private func comparison(_ old: Candidate, _ new: Candidate) -> String {
        if old.inode != new.inode || old.device != new.device {
            return "Different folder identity at the same path."
        }
        if old.modified != new.modified {
            return "Last write   \(Format.age(old.modified)) → \(Format.age(new.modified))"
        }
        if old.bytes != new.bytes {
            return "Allocation   \(Format.size(old.bytes)) → \(Format.size(new.bytes))"
        }
        if old.files != new.files { return "Files   \(old.files) → \(new.files)" }
        return "The recorded inventory or eligibility changed."
    }
}
