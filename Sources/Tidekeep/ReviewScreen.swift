import SwiftUI
import TideCore

struct ReviewScreen: View {
    let model: Workspace

    var body: some View {
        if model.selection.isEmpty {
            VStack(spacing: 15) {
                EmptyPanel(
                    model: model, symbol: "tray", title: "Your review is empty",
                    description:
                        "Select eligible caches in Developer. A second check runs before any folder moves.")
                if model.report != nil {
                    Button("Browse developer caches") { model.navigate(.caches) }.buttonStyle(PillButton())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    TileIcon(symbol: "tray.full.fill", tint: .ocean, size: 58)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(Format.size(model.selectedBytes)) selected")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text(
                            "\(model.selection.count) \(model.selection.count == 1 ? "folder" : "folders") · estimated allocation"
                        )
                        .captionStyle()
                    }
                    Spacer()
                    Button("Edit") { model.navigate(.caches) }.actionStyle()
                    Button {
                        model.prepare()
                    } label: {
                        Label(
                            model.isSample ? "Review sample" : "Review moves",
                            systemImage: "shield.lefthalf.filled")
                    }.buttonStyle(PillButton()).disabled(!model.canReview)
                }.padding(22).surface()
                VStack(alignment: .leading, spacing: 17) {
                    SectionTitle("Selected caches") {
                        Button {
                            model.panel = .policy
                        } label: {
                            Label("Try the safety checks", systemImage: "flask")
                        }.actionStyle().help("Open the isolated decision simulator")
                    }
                    ForEach(model.selection) { item in
                        Divider()
                        HStack(alignment: .top, spacing: 13) {
                            TileIcon(symbol: ToolKind(item.kind).symbol, tint: ToolKind(item.kind).color)
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(item.project).font(.headline)
                                    Text(Format.size(item.bytes)).fontWeight(.semibold)
                                    Spacer()
                                    if !model.isSample { RevealButton(model: model, path: item.path) }
                                    Button {
                                        model.toggleSelection(item)
                                    } label: {
                                        Image(systemName: "minus.circle").foregroundStyle(Color.muted)
                                    }.buttonStyle(.plain).accessibilityLabel("Remove \(item.path) from review")
                                        .help("Remove from review")
                                }
                                FullPath(model: model, path: item.path)
                                Text("\(item.files.formatted()) files · \(Format.age(item.modified))")
                                    .captionStyle()
                            }
                        }
                    }
                }.padding(21).surface()
                VStack(alignment: .leading, spacing: 11) {
                    Note(
                        symbol: "arrow.triangle.2.circlepath",
                        text:
                            "Close builds and Python processes using these folders. The next build or import may take longer."
                    )
                    Note(
                        symbol: "checkmark.shield",
                        text:
                            "Rechecking covers the whole selection and each folder before its move. A changed entry stops the remaining moves."
                    )
                    Note(
                        symbol: "trash",
                        text:
                            "Trash still uses storage. Restore in Finder while the folder is still there. Tidekeep never empties Trash."
                    )
                }.padding(.horizontal, 4)
            }
        }
    }
}

struct FullPath: View {
    let model: Workspace
    let path: String
    var body: some View {
        Text(model.origin + "/" + path).font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Color.muted).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ApprovalSheet: View {
    let model: Workspace
    let draft: Approval
    @State private var changed = false
    @State private var checked = false
    private var checksBytecode: Bool { draft.candidates.contains { $0.kind == "pythonBytecode" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 13) {
                TileIcon(
                    symbol: model.isSample ? "sparkles" : "trash.fill",
                    tint: model.isSample ? .iris : .coral, size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.isSample ? "Try a sample review" : "Move these caches to Trash?")
                        .font(.title2.bold())
                    Text("\(draft.candidates.count) selected · \(Format.size(draft.bytes)) allocated")
                        .captionStyle()
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(draft.candidates) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.project).fontWeight(.semibold)
                                Spacer()
                                Text("\(item.files.formatted()) files · \(Format.size(item.bytes))")
                                    .captionStyle()
                            }
                            FullPath(model: model, path: item.path)
                        }
                        if item.path != draft.candidates.last?.path { Divider() }
                    }
                }.padding(14)
            }
            .frame(maxHeight: checksBytecode ? 150 : 200).fixedSize(horizontal: false, vertical: true)
            .background(Color.soft, in: RoundedRectangle(cornerRadius: 13))
            if model.isSample {
                Note(symbol: "sparkles", text: "This simulation has no access to your files.", tint: .iris)
                if draft.candidates.contains(where: { $0.project == "Orbit" }) {
                    Toggle("Simulate a build starting in Orbit after approval", isOn: $changed)
                        .toggleStyle(.checkbox)
                }
            } else {
                if checksBytecode {
                    Note(
                        symbol: "doc.text.magnifyingglass",
                        text:
                            "Tidekeep will read the selected .pyc files locally before moving anything and again before each Python move. It checks source metadata without opening the .py files.",
                        tint: .ocean)
                }
                Note(
                    symbol: "exclamationmark.triangle",
                    text:
                        "Each entire folder and its contents will move. Check for anything you saved there. A future build or import may recreate the folder.",
                    tint: .amber)
                Note(
                    symbol: "clock",
                    text:
                        "Recovery depends on Trash. Moving a folder there does not immediately free its space.")
                Toggle(
                    checksBytecode
                        ? "I approve bytecode checks and stopped tasks using these caches."
                        : "I checked the paths and stopped tasks using these caches.", isOn: $checked
                )
                .toggleStyle(.checkbox)
            }
            if let plan = draft.plan {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    actions(remaining: plan.remainingSeconds)
                }
            } else {
                actions(remaining: nil)
            }
        }.padding(25).frame(width: 570)
    }

    private func actions(remaining: Int?) -> some View {
        HStack(spacing: 14) {
            if let remaining {
                if remaining == 0 {
                    Text("Review expired").foregroundStyle(Color.amber)
                } else {
                    Label(
                        String(format: "Expires in %d:%02d", remaining / 60, remaining % 60),
                        systemImage: "hourglass"
                    )
                    .font(.callout).monospacedDigit().foregroundStyle(
                        remaining < 60 ? Color.amber : Color.muted
                    )
                    .help("Each move needs a fresh check before this approval expires.")
                }
            }
            Spacer()
            Button("Cancel") { model.panel = nil }.keyboardShortcut(.cancelAction)
            if remaining == 0 {
                Button("Rescan folder") {
                    model.panel = nil
                    model.rescan()
                }.buttonStyle(PillButton())
            } else {
                Button {
                    model.execute(draft, simulateChange: changed)
                } label: {
                    Text(model.isSample ? "Run simulation" : "Recheck and move to Trash")
                }.buttonStyle(PillButton(tint: model.isSample ? Color(hex: 0x086ecf) : Color(hex: 0xb83342)))
                    .disabled(!model.isSample && !checked)
            }
        }
    }
}

struct ActivityScreen: View {
    let model: Workspace
    @State private var clear = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let result = model.result {
                ReviewResultView(model: model, result: result)
            }
            if !model.journalAvailable && !model.isSample {
                Note(
                    symbol: "exclamationmark.triangle",
                    text: "Local activity is unavailable. Cleanup is disabled.", tint: .amber)
            }
            if model.isSample {
                Note(
                    symbol: "sparkles",
                    text:
                        "Sample reviews do not create activity records. Close the sample to view local activity.",
                    tint: .iris)
            } else if model.history.isEmpty {
                EmptyPanel(
                    model: model, symbol: "clock.arrow.circlepath", title: "No moves recorded",
                    description:
                        "Activity keeps local receipts for cleanup attempts. Scans, comparisons and samples leave no entries here."
                )
            } else {
                HStack {
                    Text("Local receipts · no file names or paths").captionStyle()
                    Spacer()
                    Button("Clear activity…") { clear = true }.actionStyle()

                }
                .confirmationDialog("Clear all activity?", isPresented: $clear, titleVisibility: .visible) {
                    Button("Clear records", role: .destructive) { Task { await model.clearHistory() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(
                        model.history.contains { $0.items.contains { $0.state == .uncertain } }
                            ? "Unconfirmed outcomes will also disappear. Check the original folders and Trash first. No files will move."
                            : "This erases local receipts only. It does not affect files or Trash.")
                }
                ForEach(model.history) { receipt in
                    ReceiptPanel(receipt: receipt, latest: model.lastReceipt?.id == receipt.id)
                }
                Note(
                    symbol: "trash",
                    text:
                        "Open Trash in Finder to inspect or recover a folder. If a build recreated its original path, drag the copy to a separate location first. No automatic recovery is attempted."
                )
            }
        }.task { await model.refreshHistory() }
    }
}

private struct ReceiptPanel: View {
    let receipt: CleanupReceipt
    let latest: Bool
    @State private var expanded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 13) {
                    TileIcon(
                        symbol: receipt.needsReview ? "exclamationmark.circle.fill" : "checkmark.seal.fill",
                        tint: receipt.needsReview ? .amber : .lagoon)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(
                            "\(receipt.movedCount) of \(receipt.items.count) moved to Trash · \(Format.size(receipt.movedBytes))"
                        )
                        .font(.headline)
                        Text(receipt.createdAt.formatted(date: .abbreviated, time: .standard)).captionStyle()
                    }
                    Spacer()
                    if receipt.needsReview { Tag(text: "Check outcome", tint: .amber) }
                    Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }.buttonStyle(PressStyle())
            if expanded {
                ForEach(receipt.items) { item in
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Text("#\(item.id+1)").monospacedDigit().foregroundStyle(Color.muted)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(ToolKind(item.kind).title) · \(Format.size(item.bytes))").fontWeight(
                                .medium)
                            Text(item.detail).captionStyle()
                        }
                        Spacer()
                        Tag(
                            text: item.state.rawValue.capitalized, tint: item.state == .moved ? .lagoon : .amber
                        )
                    }
                }
            }
        }.padding(20).surface().onAppear { expanded = latest || receipt.needsReview }
    }
}
