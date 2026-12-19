import SwiftUI

enum Appearance: String, CaseIterable {
    case automatic = "System"
    case light = "Light"
    case dark = "Dark"
    var scheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

#if !GALLERY
@main
struct TidekeepApp: App {
    @State private var workspace = Workspace()
    @AppStorage("appearance") private var appearance = Appearance.automatic
    @AppStorage("menuBar") private var menuBar = false
    var body: some Scene {
        Window("Tidekeep", id: "main") {
            RootView(workspace: workspace)
                .preferredColorScheme(appearance.scheme)
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    workspace.accept(FolderGrant(adopting: url))
                }
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 785)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan Folder…") { workspace.choose() }.keyboardShortcut("o")
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
                Button("Rescan") { workspace.rescan() }.keyboardShortcut("r")
                    .disabled(
                        workspace.active || workspace.choosing || workspace.panel != nil
                            || workspace.report == nil || workspace.isSample)
                Button("Close Folder") { workspace.closeFolder() }.keyboardShortcut(
                    "w", modifiers: [.shift, .command]
                )
                .disabled(
                    workspace.active || workspace.choosing || workspace.panel != nil || workspace.report == nil)
                Divider()
                Button("Open Sample Workspace") { workspace.showExample() }
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { workspace.panel = .preferences }.keyboardShortcut(",")
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Tidekeep") { workspace.panel = .about }
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
            }
            CommandGroup(replacing: .help) {
                Button("Tidekeep Guide") { workspace.panel = .guide }
                    .keyboardShortcut("/", modifiers: [.shift, .command])
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
                Button("Decision Simulator") { workspace.panel = .policy }
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
            }
            CommandMenu("Navigate") {
                Button("Quick Open…") { workspace.panel = .quickOpen }
                    .keyboardShortcut("k", modifiers: .command)
                    .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
                Divider()
                ForEach(Array(Page.allCases.enumerated()), id: \.offset) { index, page in
                    Button(page.rawValue) { workspace.navigate(page) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                        .disabled(workspace.active || workspace.choosing || workspace.panel != nil)
                }
            }
        }
        MenuBarExtra("Tidekeep", systemImage: "water.waves", isInserted: $menuBar) {
            Glance(model: workspace)
        }.menuBarExtraStyle(.window)
    }
}
#endif
