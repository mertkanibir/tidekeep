import SwiftUI

/// The guide is entirely local, and never opens a file or starts a scan.
struct HelpGuide: View {
    enum Topic: String, CaseIterable {
        case start = "Start here"
        case space = "Disk space"
        case safety = "Safety"
        case recovery = "Recovery"
        case keys = "Shortcuts"
    }

    let close: () -> Void
    @State private var topic = Topic.start
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("Tidekeep guide").font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.muted)
                }.keyboardShortcut(.cancelAction).buttonStyle(.plain).accessibilityLabel("Close guide")
            }
            TideSwitch("Guide section", choices: Topic.allCases, value: $topic) { $0.rawValue }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    content
                }
                .padding(.trailing, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 335)
            .id(topic)
            .transition(reduce ? .identity : .opacity)
            .animation(reduce ? nil : .easeOut(duration: 0.16), value: topic)
            Divider()
            Label("No account, network connection or Full Disk Access needed.", systemImage: "lock.fill")
                .font(.callout).foregroundStyle(Color.lagoon)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(30)
    }

    @ViewBuilder private var content: some View {
        switch topic {
        case .start:
            row(
                "sailboat.fill", "Try the sample first",
                "Choose Try a sample on the wave. Two Orbit checkouts illustrate why paths matter. The active one is pinned. No real project is opened."
            )
            row(
                "folder.fill", "Choose a local folder",
                "Press ⌘O and select one project or its parent. To scan Downloads or Xcode’s DerivedData, use the shortcuts on the wave. A folder dropped on the Dock icon opens directly."
            )
            row(
                "chart.pie.fill", "Follow the largest folders",
                "Select a folder in Overview to explore its contents in Map. Caches shows build output. Plan suggests whole folders without selecting anything."
            )
            row(
                "pin.fill", "Keep active work",
                "Pin a cache to exclude it from review. Press ⌘K to find an item by name, tool or path.")
        case .space:
            row(
                "internaldrive.fill", "Available space",
                "The number on the wave starts with available disk space. After scanning, it shows the selected folder’s allocation. Hover an entry to inspect its size. Other apps, snapshots and system activity affect this number."
            )
            row(
                "square.stack.3d.up.fill", "Allocated and logical size",
                "Allocated size estimates file blocks. Logical size measures the length of the data. Hard links count once, and APFS copies may still share blocks."
            )
            row(
                "doc.on.doc.fill", "Compare matching data",
                "Files shows up to 100 entries ranked by allocation. Duplicates asks before checking the contents of same-length files. Matching data does not mean a copy is disposable."
            )
            row(
                "trash.fill", "After a move",
                "Files normally keep using space while in Trash. Tidekeep never empties it or claims the selected size is immediately available."
            )
        case .safety:
            row(
                "checkmark.shield.fill", "What can move",
                "Only supported Cargo incremental and CPython bytecode folders unchanged for at least 14 days can qualify. Other discoveries stay inspection-only. Metadata alone cannot prove that a folder is idle."
            )
            row(
                "eye.fill", "What Tidekeep reads",
                "Scanning uses metadata. Explicit comparison reads eligible local file data. Confirming Python cleanup checks supported 3.9 or 3.15 bytecode locally. It does not open Python source contents or run Python."
            )
            row(
                "hand.raised.fill", "Before confirming",
                "Stop related tasks, check the whole folder for anything you saved there, and keep backups. Skip untrusted workspaces. Approval lasts up to five minutes. Changes stop remaining moves, though a concurrent writer can still race the last check."
            )
            row(
                "lock.fill", "What stays here",
                "Close the folder to forget the scan. Settings and protection hashes stay local. Saved activity omits names and paths and expires after 30 days."
            )
        case .recovery:
            row(
                "clock.arrow.circlepath", "Read the receipt",
                "Activity shows which moves finished and which were skipped. Copy any paths you need before closing or rescanning. A stopped batch can include earlier successful moves."
            )
            row(
                "trash.fill", "Restore in Finder",
                "Open Trash and check the original location. Choose Put Back when available. If the path has been recreated, first drag the recovered copy to a separate location."
            )
            row(
                "questionmark.circle.fill", "If the outcome is uncertain",
                "Check the original location and Trash before trying again. Never overwrite a new folder to restore an old one. Tidekeep will not retry an interrupted action."
            )
            row(
                "exclamationmark.triangle.fill", "If Trash was emptied",
                "Restoration through Finder may no longer be possible. Check your backups before rebuilding or reimporting anything."
            )
        case .keys:
            ForEach(Self.shortcuts, id: \.0) { key, caption in
                HStack {
                    Text(caption)
                    Spacer()
                    Text(key).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.soft, in: RoundedRectangle(cornerRadius: 6))
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TileIcon(symbol: icon, size: 34)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(caption).captionStyle().lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static let shortcuts = [
        ("⌘O", "Choose a folder"), ("⌘R", "Rescan your folder"), ("⇧⌘W", "Close folder"),
        ("⌘K", "Quick Open"), ("⌘1 – ⌘8", "Switch tools in workspace order"),
        ("⌘[", "Go up one level in the map"),
        ("⌘,", "Settings"), ("Esc", "Go back or stop an operation"), ("⌘/", "Open this guide"),
    ]
}
