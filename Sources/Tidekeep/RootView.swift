import SwiftUI
import TideCore

struct StageLayout {
    let size: CGSize
    let open: Bool
    var edge: CGFloat { min(24, max(14, size.width * 0.015)) }
    var top: CGFloat { size.height < 700 ? 54 : 62 }
    var width: CGFloat { min(1010, max(620, size.width * 0.59)) }
    var height: CGFloat { size.height - top - edge }
    var left: CGFloat { size.width - edge - width }
    var anchorX: CGFloat { open ? left * 0.51 : size.width * 0.5 }
    var anchorY: CGFloat { size.height * (open ? 0.432 : 0.422) }
    var diameter: CGFloat {
        open ? min(left * 0.745, size.height * 0.465, 515) : min(size.height * 0.466, 478)
    }
    var readoutY: CGFloat { anchorY + diameter * 0.63 }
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
                OceanScene()
                WindowDragArea()
                if open {
                    WorkSurface(model: workspace, layout: layout)
                        .frame(width: layout.width, height: layout.height)
                        .offset(x: layout.left, y: layout.top)
                        .transition(reduce ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
                        .disabled(workspace.active).accessibilityHidden(workspace.active)
                }
                DepthLens(model: workspace, diameter: 400, focused: receivingFolder)
                    .scaleEffect(layout.diameter / 400)
                    .position(x: layout.anchorX, y: layout.anchorY)
                    .allowsHitTesting(false)
                if !open && workspace.job == nil {
                    DriveTitle(name: workspace.volume.name)
                        .position(x: layout.anchorX, y: layout.anchorY - layout.diameter * 0.66)
                        .transition(.opacity)
                }
                LensActions(model: workspace, layout: layout)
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
        .background(Color(hex: 0x04142d))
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
                    Image(systemName: "water.waves").font(.system(size: 21, weight: .medium))
                    Text("Tidekeep").font(.system(size: 19, weight: .semibold)).tracking(-0.56)
                }.foregroundStyle(.white)
            }.buttonStyle(PressStyle()).accessibilityLabel("Tidekeep overview").help("Return to overview")
            if model.isSample {
                Text("Sample").font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(
                        .white.opacity(0.16), in: Capsule()
                    )
                    .help("This scan uses simulated files")
            }
            Spacer()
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
            HeaderControl(symbol: "clock.arrow.circlepath", name: "Activity", active: model.page == .history) {
                model.navigate(model.page == .history ? model.previousTool : .history)
            }
            HeaderControl(
                symbol: "gearshape", name: "Settings (⌘,)", active: model.panel?.id == Panel.preferences.id
            ) {
                model.panel = model.panel?.id == Panel.preferences.id ? nil : .preferences
            }
        }
        .padding(.leading, 95).padding(.trailing, 20)
        .disabled(model.active || model.choosing || model.modal != nil)
    }
}

struct HeaderControl: View {
    let symbol: String
    let name: String
    var active = false
    var action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? Color(hex: 0x083159) : .white)
                .frame(width: 35, height: 35)
                .background(active ? Color.white : .white.opacity(hovered ? 0.29 : 0.135), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(hovered ? 0.65 : 0.26), lineWidth: 0.9))
        }.buttonStyle(PressStyle()).onHover { hovered = $0 }.help(name).accessibilityLabel(name)
    }
}

struct LensActions: View {
    let model: Workspace
    let layout: StageLayout
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AccessibilityFocusState private var focus: Bool
    private var narrow: Bool { layout.size.height < 720 }
    var body: some View {
        VStack(spacing: narrow ? 15 : 21) {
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
                    .font(.system(size: layout.left < 401 ? 14 : 16, weight: .regular))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    Text(Format.size(model.volume.available) + " available on " + model.volume.name)
                        .font(.system(size: 12.5, weight: .regular)).opacity(0.78)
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
                    DriveTitle(name: model.volume.name)
                    returnButton
                } else {
                    if model.volume.total > 0 {
                        Text(
                            "\(Format.size(model.volume.used)) used  ·  \(Format.size(model.volume.total)) total"
                        )
                        .font(.system(size: 16, weight: .regular)).monospacedDigit()
                    }
                    Button {
                        model.choose()
                    } label: {
                        Label("Scan a folder", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(SeaButton(primary: true))
                    .help("Select or drop a folder to inspect its storage")
                    HStack(spacing: 21) {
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
                    }.font(.system(size: 13.5, weight: .medium)).buttonStyle(PressStyle())
                }
            }
        }
        .frame(width: layout.open ? max(280, layout.left - 38) : 530)
        .foregroundStyle(Color.white)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .position(x: layout.anchorX, y: layout.readoutY + (narrow ? 57 : 69))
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
            .font(.system(size: primary ? 17 : 15, weight: primary ? .semibold : .medium))
            .padding(.horizontal, primary ? 33 : 23).frame(height: primary ? 54 : 44)
            .foregroundStyle(primary ? Color(hex: 0x09224c) : .white)
            .background {
                Capsule().fill(
                    primary
                        ? LinearGradient(
                            colors: [.white, Color(hex: 0xd0f6ff)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [.white.opacity(0.24), .white.opacity(0.09)], startPoint: .top,
                            endPoint: .bottom))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(primary ? 0.87 : 0.44), lineWidth: 1))
            .shadow(color: Color(hex: 0x011131).opacity(0.22), radius: 10, y: 5)
            .clipShape(Capsule()).contentShape(Capsule()).opacity(enabled ? 1 : 0.5)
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
            Image(systemName: symbol).font(.system(size: 38, weight: .light)).foregroundStyle(Color.ocean)
            Text(title).font(.title2.weight(.semibold))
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
    var body: some View {
        Label(name, systemImage: "internaldrive")
            .font(.system(size: 16, weight: .medium))
            .lineLimit(1).foregroundStyle(.white).shadow(color: .black.opacity(0.32), radius: 4)
            .frame(width: 380)
    }
}
