import SwiftUI
import TideCore

struct StageLayout {
    let size: CGSize
    let open: Bool
    var edge: CGFloat { min(24, max(14, size.width * 0.015)) }
    var top: CGFloat { size.height < 700 ? 58 : 69 }
    var width: CGFloat { min(1040, max(620, size.width * 0.555)) }
    var height: CGFloat { size.height - top - edge }
    var left: CGFloat { size.width - edge - width }
    var anchorX: CGFloat { open ? left * 0.436 : size.width * 0.278 }
    var anchorY: CGFloat { size.height * (open ? 0.554 : 0.538) }
    var diameter: CGFloat {
        open ? min(left * 0.716, size.height * 0.48, 446) : min(size.width * 0.43, size.height * 0.548, 498)
    }
    var readoutY: CGFloat { anchorY + diameter * 0.26 }
    var diskY: CGFloat { anchorY - diameter * 0.19 }
    var overviewCount: Int { max(6, min(8, Int((height - 252) / 69))) }
}

struct RootView: View {
    @Bindable var workspace: Workspace
    @State private var receivingFolder = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var spring: Animation? { reduce ? nil : .spring(duration: 0.67, bounce: 0.075) }

    var body: some View {
        GeometryReader { geo in
            let open = workspace.isExpanded
            let layout = StageLayout(size: geo.size, open: open)
            ZStack(alignment: .topLeading) {
                OceanScene(layout: layout)
                WindowDragArea()
                if open {
                    WorkSurface(model: workspace, layout: layout)
                        .frame(width: layout.width, height: layout.height)
                        .offset(x: layout.left, y: layout.top)
                        .transition(reduce ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
                        .disabled(workspace.active).accessibilityHidden(workspace.active)
                }
                WaveGauge(model: workspace, diameter: 400, focused: receivingFolder)
                    .scaleEffect(layout.diameter / 400)
                    .position(x: layout.anchorX, y: layout.anchorY)
                    .allowsHitTesting(false)
                if !open && workspace.job == nil {
                    DriveTitle(name: workspace.volume.name, maximum: min(layout.diameter * 0.79, 362))
                        .position(x: layout.anchorX, y: layout.diskY)
                        .transition(.opacity)
                }
                WaveActions(model: workspace, layout: layout)
                OceanHeader(model: workspace)
                    .frame(height: layout.top)
                if let note = workspace.feedback, !open {
                    FeedbackBar(model: workspace, notice: note)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .padding(.top, layout.top + 8)
                }
                if receivingFolder && !workspace.active {
                    RoundedRectangle(cornerRadius: 25).strokeBorder(.white.opacity(0.93), lineWidth: 2.5)
                        .padding(10).allowsHitTesting(false)
                    Label("Drop to choose this folder", systemImage: "folder.badge.plus")
                        .font(.headline).foregroundStyle(Color.ink)
                        .padding(16).background(Color.card, in: Capsule())
                        .position(x: geo.size.width / 2, y: geo.size.height / 2).allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(spring, value: open)
            .animation(reduce ? nil : .smooth(duration: 0.25), value: receivingFolder)
            .animation(reduce ? nil : .easeInOut(duration: 0.25), value: workspace.job)
            .clipped()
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
        .frame(minWidth: 970, minHeight: 650)
        .foregroundStyle(Color.ink)
        .background(Color(hex: 0x613edd))
        .ignoresSafeArea()
        .tint(Color.ocean)
        .sheet(item: $workspace.modal) { panel in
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
}

struct OceanHeader: View {
    let model: Workspace
    var body: some View {
        HStack(spacing: 9) {
            Button {
                model.navigate(.overview)
            } label: {
                HStack(spacing: 9) {
                    CrestMark().frame(width: 27, height: 21)
                    Text("Tidekeep").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.56)
                }.foregroundStyle(Color.headerInk)
            }.buttonStyle(PressStyle()).accessibilityLabel("Tidekeep overview").help("Return to overview")
            if model.isSample {
                Text("Sample").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(
                    Color.headerInk
                )
                .padding(.horizontal, 9).padding(.vertical, 4).background(
                    Color.headerInk.opacity(0.09), in: Capsule()
                )
                .help("This scan uses simulated files")
            }
            Spacer()
            HStack(spacing: 3) {
                HeaderControl(
                    symbol: "magnifyingglass", name: "Quick Open (⌘K)",
                    active: model.panel?.id == Panel.quickOpen.id
                ) {
                    model.panel = model.panel?.id == Panel.quickOpen.id ? nil : .quickOpen
                }
                if model.report != nil {
                    HeaderControl(symbol: "pin", name: "Protected caches", active: model.page == .pins) {
                        model.navigate(model.page == .pins ? model.previousTool : .pins)
                    }
                }
                HeaderControl(
                    symbol: "clock.arrow.circlepath", name: "Activity", active: model.page == .history
                ) {
                    model.navigate(model.page == .history ? model.previousTool : .history)
                }
                HeaderControl(
                    symbol: "gearshape", name: "Settings (⌘,)", active: model.panel?.id == Panel.preferences.id
                ) {
                    model.panel = model.panel?.id == Panel.preferences.id ? nil : .preferences
                }
            }
            .padding(4)
            .background(Color.card.opacity(0.88), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.card.opacity(0.64), lineWidth: 1)).clipShape(Capsule())
            .shadow(color: Color(hex: 0x351950).opacity(0.1), radius: 7, y: 3)
        }
        .padding(.leading, 94).padding(.trailing, 20)
        .disabled(model.active || model.choosing || model.modal != nil)
    }
}

struct HeaderControl: View {
    let symbol: String
    let name: String
    var active = false
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? Color.white : Color.ink)
                .frame(width: 35, height: 35)
                .background(active ? Color.violet : Color.ink.opacity(hovered ? 0.09 : 0), in: Circle())
                .scaleEffect(hovered && !reduce ? 1.035 : 1)
                .animation(reduce ? nil : .snappy(duration: 0.17), value: hovered)
        }.buttonStyle(PressStyle()).onHover { hovered = $0 }.help(name).accessibilityLabel(name)
    }
}

struct WaveActions: View {
    let model: Workspace
    let layout: StageLayout
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AccessibilityFocusState private var focus: Bool
    private var narrow: Bool { layout.size.height < 720 }
    var body: some View {
        VStack(spacing: narrow ? 16 : 20) {
            if let job = model.job {
                Text(model.operationTitle).font(.title3.weight(.medium))
                Text(detail(job)).font(.system(size: 13.5)).opacity(0.86)
                    .lineLimit(2).multilineTextAlignment(.center)
                Button(model.stopTitle) { model.stop() }.buttonStyle(SeaButton())
                    .keyboardShortcut(.cancelAction).disabled(model.isStopping)
                    .accessibilityFocused($focus).onAppear { focus = true }
            } else {
                if layout.open, let report = model.report {
                    HStack(spacing: 16) {
                        Text("\(report.files.formatted()) files")
                        Rectangle().fill(.white.opacity(0.4)).frame(width: 1, height: 17)
                        Text("\(report.folders.formatted()) folders")
                    }
                    .font(.system(size: layout.left < 401 ? 13.5 : 16, weight: .medium, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    Text(Format.size(model.volume.available) + " available on " + model.volume.name)
                        .font(.system(size: 12.5, weight: .medium)).opacity(0.90)
                        .lineLimit(1).truncationMode(.middle).padding(.top, -9)
                    if model.showingInspector {
                        returnButton
                    } else {
                        Button {
                            model.choose()
                        } label: {
                            Label("Scan another folder", systemImage: "folder.badge.plus")
                        }.buttonStyle(SeaButton()).help("Choose a new folder (⌘O)")
                    }
                } else if model.showingInspector {
                    DriveTitle(name: model.volume.name, maximum: layout.left * 0.75)
                    returnButton
                } else {
                    if model.volume.total > 0 {
                        Text(
                            "\(Format.size(model.volume.used)) used  ·  \(Format.size(model.volume.total)) total"
                        )
                        .font(.system(size: narrow ? 14.5 : 16, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    }
                    Button {
                        model.choose()
                    } label: {
                        Label("Scan a folder", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(SeaButton(primary: true))
                    .help("Select or drop a folder to inspect its storage")
                    HStack(spacing: narrow ? 15 : 21) {
                        Button {
                            model.choose(.downloads)
                        } label: {
                            Label("Downloads", systemImage: "arrow.down.circle")
                        }
                        Button {
                            model.choose(.xcode)
                        } label: {
                            Label("Xcode", systemImage: "hammer")
                        }
                        if !layout.open {
                            Divider().overlay(.white.opacity(0.3)).frame(height: 16)
                            Button {
                                model.showExample()
                            } label: {
                                Label("Try a sample", systemImage: "play.circle")
                            }
                        }
                    }.font(.system(size: 13.5, weight: .semibold, design: .rounded)).buttonStyle(PressStyle())
                }
            }
        }
        .frame(width: layout.open ? min(layout.left * 0.78, 430) : 460)
        .foregroundStyle(Color.white)
        .shadow(color: Color(hex: 0x241473).opacity(0.16), radius: 2, y: 1)
        .position(
            x: layout.anchorX, y: layout.readoutY + (layout.open ? (narrow ? 59 : 68) : (narrow ? 74 : 83))
        )
        .animation(reduce ? nil : .smooth(duration: 0.3), value: model.job)
    }
    private var returnButton: some View {
        Button {
            model.dismissPanel()
        } label: {
            Label(
                model.fromQuickOpen
                    ? "Back to Quick Open"
                    : model.fromSettings
                        ? "Back to Settings"
                        : (model.report == nil && model.page == .overview
                            ? "Back to disk" : "Back to " + model.page.rawValue), systemImage: "arrow.left")
        }.buttonStyle(SeaButton())
    }
    private func detail(_ job: Job) -> String {
        switch job {
        case .scan: "\(model.entries.formatted()) entries measured"
        case .refresh: "Updating the folder view"
        case .compare:
            model.comparisonTotal == 0
                ? "Looking for same-size files" : "\(model.comparisonCount) of \(model.comparisonTotal) checked"
        case .recheck:
            model.isSample
                ? "Simulating changes to the selection" : "An operation already in progress may finish."
        }
    }
}

struct SeaButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: primary ? 18 : 15, weight: .semibold, design: .rounded))
            .padding(.horizontal, primary ? 34 : 22).frame(height: primary ? 56 : 44)
            .foregroundStyle(primary ? Color(hex: 0x352360) : Color.white)
            .background {
                Capsule().fill(primary ? Color(hex: 0xfff3df) : Color.white.opacity(0.16))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(primary ? 0.80 : 0.5), lineWidth: 1.1)).clipShape(
                Capsule()
            )
            .contentShape(Capsule())
            .shadow(
                color: Color(hex: 0x261672).opacity(primary ? 0.24 : 0.07), radius: primary ? 9 : 3,
                y: primary ? 5 : 2
            ).opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduce ? 0.964 : 1)
            .animation(reduce ? nil : .spring(duration: 0.22), value: configuration.isPressed)
    }
}

struct FeedbackBar: View {
    let model: Workspace
    let notice: Feedback
    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: notice.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.warning ? Color.amber : Color.lagoon)
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).fontWeight(.semibold)
                Text(notice.message).captionStyle().fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button {
                model.feedback = nil
            } label: {
                Image(systemName: "xmark")
            }.buttonStyle(PressStyle()).accessibilityLabel("Dismiss")
        }.padding(14).background(Color.card, in: RoundedRectangle(cornerRadius: 15))
    }
}

struct EmptyPanel: View {
    let model: Workspace
    let symbol: String
    let title: String
    let description: String
    var body: some View {
        VStack(spacing: 14) {
            EmptyIsland(symbol: symbol)
            Text(title).font(.system(size: 21, weight: .semibold, design: .rounded)).multilineTextAlignment(
                .center)
            Text(description).foregroundStyle(Color.muted).lineSpacing(3).frame(maxWidth: 390)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if model.report == nil {
                Button("Try a sample") {
                    let page = model.page
                    model.showExample()
                    model.navigate(page)
                }.buttonStyle(PillButton())
            }
        }.frame(maxWidth: .infinity, minHeight: 245).padding(20)
    }
}

struct DriveTitle: View {
    let name: String
    let maximum: CGFloat
    var body: some View {
        Label(name, systemImage: "internaldrive")
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .lineLimit(1).foregroundStyle(Color.white.opacity(0.93)).shadow(
                color: .black.opacity(0.13), radius: 3
            )
            .truncationMode(.middle).frame(width: maximum)
    }
}
