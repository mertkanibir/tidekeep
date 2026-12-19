import SwiftUI
import TideCore

/// Keep the root and nearest parent reachable even at the minimum window width.
struct MapBreadcrumbs: View {
    let root: String
    let title: String
    let trail: MapTrail
    let goUp: () -> Void
    let goBack: (Int) -> Void

    private var depth: Int { trail.levels.count }

    var body: some View {
        HStack(spacing: 8) {
            if depth > 0 {
                Button {
                    goUp()
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28).background(Color.card, in: Circle())
                        .overlay(Circle().stroke(Color.line))
                }
                .buttonStyle(PressStyle()).keyboardShortcut("[", modifiers: .command)
                .accessibilityLabel("Back to " + (depth > 1 ? trail.levels[depth - 2].title : title))
                .help("Back (⌘[)")
                .transition(.opacity)

                Button {
                    goBack(0)
                } label: {
                    rootLabel
                }.actionStyle().help(root)
                    .accessibilityLabel("Return to \(root)")
                separator
                if depth > 2 {
                    Menu {
                        ForEach(0..<(depth - 2), id: \.self) { index in
                            let level = trail.levels[index]
                            Button(level.title) { goBack(index + 1) }
                                .help(ExplorerPath.full(root: root, path: level.folder.path))
                                .accessibilityLabel("Return to \(level.folder.path)")
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 23, height: 24)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Enclosing folders").help("Enclosing folders")
                    separator
                }
                if depth > 1 {
                    let parent = trail.levels[depth - 2]
                    Button {
                        goUp()
                    } label: {
                        Text(parent.title)
                    }.actionStyle()
                        .help(ExplorerPath.full(root: root, path: parent.folder.path))
                    separator
                }
                if let level = trail.current {
                    Text(level.title).fontWeight(.semibold)
                        .accessibilityAddTraits(.isHeader)
                        .help(ExplorerPath.full(root: root, path: level.folder.path))
                }
            } else {
                rootLabel.foregroundStyle(Color.ocean).help(root).accessibilityAddTraits(.isHeader)
            }
        }
        .lineLimit(1).truncationMode(.middle).frame(height: 28)
    }

    private var rootLabel: some View {
        Label(title, systemImage: "folder.fill").font(.system(size: 13, weight: .semibold))
    }

    private var separator: some View {
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.muted).accessibilityHidden(true)
    }
}
