import SwiftUI
import TideCore

struct RootView: View {
    @Bindable var workspace: Workspace
    @State private var receivingFolder = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                Sidebar(model: workspace)
                VStack(spacing: 0) {
                    TopBar(model: workspace)
                    if let notice = workspace.feedback {
                        HStack(alignment: .top, spacing: 11) {
                            Image(
                                systemName: notice.warning
                                    ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                            )
                            .font(.title3).foregroundStyle(notice.warning ? Color.amber : Color.lagoon)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(notice.title).bold()
                                Text(notice.message).captionStyle().fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Button {
                                workspace.feedback = nil
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.plain).accessibilityLabel("Dismiss")
                        }
                        .padding(14).surface(14).padding(.horizontal, 28).padding(.bottom, 12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    ScrollViewReader { proxy in
                        ScrollView {
                            screen(proxy).id(workspace.scannedAt)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .padding(.horizontal, 28).padding(.bottom, 28).padding(.top, 1)
                        }
                    }
                    .id(workspace.page)
                    .id(workspace.navigationGeneration)
                    .transition(reduce ? .identity : .opacity.combined(with: .offset(y: 7)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.canvas)
                .clipped()
            }
            .disabled(workspace.active)
            .accessibilityHidden(workspace.active)
            if receivingFolder && !workspace.active {
                ZStack {
                    Color.black.opacity(0.36)
                    VStack(spacing: 14) {
                        TileIcon(symbol: "folder.badge.plus", tint: .ocean, size: 68)
                        Text("Drop to choose this folder").font(.title2.bold())
                        Text("Confirm in the system picker to start a local scan.").captionStyle()
                    }.padding(36).surface(24)
                }.allowsHitTesting(false).transition(.scale(scale: 0.96).combined(with: .opacity))
            }
            if let job = workspace.job {
                ScanOverlay(model: workspace, job: job).transition(.opacity)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, url.isFileURL, url.hasDirectoryPath,
                url.host == nil || url.host == "" || url.host == "localhost",
                !workspace.active, !workspace.choosing, workspace.panel == nil
            else { return false }
            return workspace.choose(startingAt: url)
        } isTargeted: {
            receivingFolder = $0
        }
        .animation(reduce ? nil : .snappy(duration: 0.25), value: receivingFolder)
        .animation(reduce ? nil : .easeOut(duration: 0.24), value: workspace.page)
        .animation(reduce ? nil : .snappy(duration: 0.25), value: workspace.feedback?.id)
        .animation(reduce ? nil : .easeInOut(duration: 0.24), value: workspace.active)
        .frame(minWidth: 970, minHeight: 650)
        .foregroundStyle(Color.ink)
        .background(Color.canvas)
        .ignoresSafeArea()
        .tint(Color.ocean)
        .sheet(item: $workspace.panel) { panel in
            PanelContent(model: workspace, panel: panel)
        }
        .task { await workspace.refreshHistory() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if let owner = notification.object as? NSWindow, owner.identifier?.rawValue == "main" {
                workspace.windowClosed()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { workspace.reloadProtections() }
        }
    }

    @ViewBuilder private func screen(_ proxy: ScrollViewProxy) -> some View {
        switch workspace.page {
        case .overview: Overview(model: workspace)
        case .history: ActivityScreen(model: workspace)
        case .pins: CacheScreen(model: workspace, pinnedOnly: true)
        case .planner: SpacePlanner(model: workspace)
        case .review: ReviewScreen(model: workspace)
        case .caches: CacheScreen(model: workspace, pinnedOnly: false)
        case .large: LargeFilesScreen(model: workspace)
        case .map: StorageMap(model: workspace, scroll: proxy)
        }
    }
}

private struct Sidebar: View {
    let model: Workspace
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hovered: Page?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let icon = NSImage(named: "Tidekeep")
                    ?? Bundle.main.url(forResource: "Tidekeep", withExtension: "icns").flatMap(
                        NSImage.init(contentsOf:))
                {
                    Image(nsImage: icon).resizable().frame(width: 45, height: 45)
                } else {
                    Image(systemName: "water.waves").font(.title.bold()).foregroundStyle(.cyan).frame(
                        width: 45, height: 45)
                }
                Text("Tidekeep").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.5)
            }.foregroundStyle(.white).padding(.leading, 3).padding(.bottom, 21)
            heading("Explore")
            group([.overview, .map, .caches, .large])
            heading("Manage").padding(.top, 19)
            group([.planner, .review, .pins, .history])
            Spacer(minLength: 12)
            if model.report != nil {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Image(systemName: model.isSample ? "sparkles" : "folder.fill")
                            .foregroundStyle(Color(hex: 0x6cd4e5))
                        Text(model.isSample ? "Sample" : model.folderName).fontWeight(.semibold).lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button {
                            model.closeFolder()
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.7))
                        }.buttonStyle(.plain).help("Close folder and clear selection").accessibilityLabel(
                            "Close folder")
                    }
                    Text(model.isSample ? "Simulated files" : "Access until closed")
                        .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.7))
                }
                .padding(12).background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 14)
            }
            Divider().overlay(.white.opacity(0.13))
            Button {
                model.panel = .preferences
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 13.5, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 12)
            }.buttonStyle(PressStyle()).padding(.top, 6).help("Settings (⌘,)")
        }
        .padding(.horizontal, 14).padding(.top, 44).padding(.bottom, 14)
        .frame(width: 203)
        .foregroundStyle(Color(hex: 0xdbe9ff))
        .background {
            LinearGradient(
                colors: [Color(hex: 0x102846), Color(hex: 0x0c203a), Color(hex: 0x122e4f)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            WindowDragArea()
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(1.2)
            .foregroundStyle(Color(hex: 0x91afcc)).padding(.leading, 12).padding(.bottom, 8)
    }

    private func group(_ pages: [Page]) -> some View {
        VStack(spacing: 4) {
            ForEach(pages) { page in
                let active = model.page == page
                let count = page == .review ? model.selected.count : page == .pins ? model.protected.count : 0
                Button {
                    model.navigate(page)
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: page.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 20).symbolRenderingMode(.hierarchical)
                        Text(page.rawValue)
                            .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                        Spacer(minLength: 0)
                        if count > 0 {
                            Text(count.formatted()).font(.caption.bold()).monospacedDigit()
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.white.opacity(0.15), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .foregroundStyle(active ? Color.white : Color(hex: 0xcddeef))
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 11)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x197cce), Color(hex: 0x1565b7)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                                .matchedGeometryEffect(id: "tab", in: selection)
                        } else if hovered == page {
                            RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.075))
                        }
                    }
                }.buttonStyle(PressStyle())
                    .onHover { hovered = $0 ? page : nil }
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.animation(reduce ? nil : .spring(duration: 0.34, bounce: 0.16), value: model.page)
    }
}

private struct TopBar: View {
    let model: Workspace
    var body: some View {
        HStack(spacing: 12) {
            Text(model.page.rawValue).font(.system(size: 27, weight: .bold)).tracking(-0.65)
                .accessibilityAddTraits(.isHeader)
            if model.isSample {
                Tag(text: "Sample", symbol: "sparkles", tint: .iris)
            }
            Spacer()
            Button {
                model.panel = .quickOpen
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold))
                    Text("⌘K").font(.system(size: 11.5, weight: .medium, design: .rounded))
                }
                .padding(.horizontal, 12).frame(height: 35)
                .foregroundStyle(Color.muted).background(Color.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.line))
            }.buttonStyle(PressStyle()).accessibilityLabel("Quick Open").help("Quick Open (⌘K)")
            if model.report != nil {
                if model.stale {
                    Tag(text: "Rescan needed", symbol: "exclamationmark.triangle", tint: .amber)
                }
                if !model.isSample {
                    Button {
                        model.panel = .coverage
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.plain).font(.system(size: 16)).help("Scan coverage").accessibilityLabel(
                        "Scan coverage")
                }
                Button {
                    model.rescan()
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold))
                        .frame(width: 35, height: 35).background(Color.card, in: Circle())
                        .overlay(Circle().stroke(Color.line))
                }
                .buttonStyle(PressStyle()).help(model.isSample ? "Reset sample" : "Rescan (⌘R)")
                .accessibilityLabel(model.isSample ? "Reset sample" : "Rescan")
            }
            Button {
                model.choose()
            } label: {
                Label("Scan folder", systemImage: "folder.badge.plus")
            }.buttonStyle(PillButton()).help("Choose a folder to scan (⌘O)")
        }
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 19)
        .background(WindowDragArea())
    }
}

struct EmptyPanel: View {
    let model: Workspace
    let symbol: String
    let title: String
    let description: String
    var body: some View {
        VStack(spacing: 17) {
            TileIcon(symbol: symbol, size: 68)
            Text(title).font(.title2.bold())
            Text(description).foregroundStyle(Color.muted).lineSpacing(3).frame(maxWidth: 390)
                .multilineTextAlignment(.center)
            if model.report == nil {
                HStack(spacing: 20) {
                    Button("Choose folder") { model.choose() }.buttonStyle(PillButton())
                    Button("Try a sample") {
                        let page = model.page
                        model.showExample()
                        model.navigate(page)
                    }.actionStyle()
                }.padding(.top, 6)
            }
        }.frame(maxWidth: .infinity, minHeight: 375).padding(28).surface()
    }
}

struct ScanOverlay: View {
    let model: Workspace
    let job: Job
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var wave = false
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.34).ignoresSafeArea()
            VStack(spacing: 14) {
                ZStack {
                    if !reduce {
                        ForEach(0..<3, id: \.self) { n in
                            Circle().stroke(Color.ocean.opacity(wave ? 0 : 0.6), lineWidth: 1.5)
                                .scaleEffect(wave ? 1 : 0.32)
                                .animation(
                                    .easeOut(duration: 2).repeatForever(autoreverses: false)
                                        .delay(Double(n) * 0.6), value: wave)
                        }
                    }
                    Image(systemName: job == .recheck ? "shield.lefthalf.filled" : "waveform.path.ecg")
                        .font(.title).foregroundStyle(.white).frame(width: 60, height: 60)
                        .background(Color(hex: 0x0978ce).gradient, in: Circle())
                }.frame(width: 136, height: 136)
                Text(model.operationTitle).font(.title2.bold())
                if job == .scan {
                    Text("\(model.entries.formatted()) entries  ·  \(Format.size(model.bytes)) allocated")
                        .monospacedDigit().foregroundStyle(Color.muted)
                } else if job == .refresh {
                    Text("Moves are finished. Updating the folder view.").captionStyle()
                } else {
                    Text(
                        job == .compare
                            ? (model.comparisonTotal == 0
                                ? "Checking local file contents"
                                : "Hashing \(model.comparisonCount) of \(model.comparisonTotal) files, then comparing bytes")
                            : model.isSample
                                ? "Testing the sample selection"
                                : "A move already in progress may still finish."
                    )
                    .foregroundStyle(Color.muted)
                }
                Button(model.stopTitle) { model.stop() }.keyboardShortcut(.cancelAction)
                    .accessibilityFocused($focused)
                    .disabled(model.isStopping).padding(.top, 6)
            }
            .padding(.horizontal, 38).padding(.bottom, 34).padding(.top, 14)
            .frame(minWidth: 350).surface(26)
        }
        .onAppear {
            wave = true
            focused = true
        }
    }
}
