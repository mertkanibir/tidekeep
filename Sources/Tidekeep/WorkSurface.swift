import SwiftUI
import TideCore

struct WorkSurface: View {
    let model: Workspace
    let layout: StageLayout
    @State private var scopeOpen = false
    @Namespace private var cursor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    private var auxiliary: Bool { !Page.tools.contains(model.page) }
    private var narrow: Bool { layout.width < 680 }
    private var insets: CGFloat { narrow ? 23 : 32 }
    private var selectedTab: Page { auxiliary ? model.previousTool : model.page }
    private var primary: Bool { model.report != nil }
    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 32, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            heading.disabled(model.showingInspector).padding(.horizontal, insets).padding(
                .top, layout.height < 620 ? 17 : 24)
            if primary {
                navigation.padding(.horizontal, insets).padding(.top, layout.height < 620 ? 11 : 18)
            } else {
                Spacer().frame(height: 20)
            }
            Rectangle().fill(Color.ink.opacity(0.14)).frame(height: 1)
            if let notice = model.feedback {
                FeedbackBar(model: model, notice: notice).padding(.horizontal, insets).padding(.top, 10)
            }
            if model.stale {
                Note(symbol: "arrow.clockwise", text: "Rescan to refresh these results.", tint: .amber).padding(
                    .horizontal, insets
                ).padding(.top, 10)
            }
            ZStack(alignment: .topLeading) {
                ToolStack(model: model, insets: insets)
                    .id(model.scannedAt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(x: model.showingInspector && !reduce ? -34 : 0)
                    .opacity(model.showingInspector ? 0 : 1)
                    .disabled(model.showingInspector)
                    .allowsHitTesting(!model.showingInspector)
                    .accessibilityHidden(model.showingInspector)
                if let panel = model.panel, panel.inline {
                    ScrollView {
                        PanelContent(model: model, panel: panel, embedded: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .transition(reduce ? .opacity : .opacity.combined(with: .offset(x: 62)))
                }
            }.clipped()
            if primary { reviewBar.disabled(model.showingInspector).opacity(model.showingInspector ? 0.5 : 1) }
        }
        .background {
            ZStack {
                if !opaque && contrast != .increased {
                    WaterPlate(diffuse: true).frame(width: layout.size.width, height: layout.size.height)
                        .offset(
                            x: layout.edge + layout.width / 2 - layout.size.width / 2,
                            y: layout.size.height / 2 - layout.top - layout.height / 2
                        )
                        .frame(width: layout.width, height: layout.height)
                        .saturation(scheme == .dark ? 1.0 : 1.06)
                }
                if opaque || contrast == .increased {
                    Color.card
                } else if scheme == .dark {
                    LinearGradient(
                        colors: [Color(hex: 0x111a36).opacity(0.80), Color(hex: 0x091429).opacity(0.74)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.58), location: 0),
                            .init(color: Color(hex: 0xf1fbff).opacity(0.64), location: 0.52),
                            .init(color: Color(hex: 0xe9f6ff).opacity(0.72), location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }.allowsHitTesting(false)
        }
        .clipShape(outline)
        .overlay(
            outline.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.85), .white.opacity(0.22), .white.opacity(0.62)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: scheme == .dark ? 0.75 : 1.1
            ).allowsHitTesting(false)
        )
        .shadow(color: Color(hex: 0x001831).opacity(0.20), radius: 22, y: 9)
        .animation(reduce ? nil : .snappy(duration: 0.26), value: model.feedback?.id)
        .animation(reduce ? nil : .smooth(duration: 0.35), value: model.showingInspector)
    }
    private var heading: some View {
        HStack(spacing: 12) {
            if auxiliary || !primary {
                Button {
                    model.navigate(primary ? model.previousTool : .overview)
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).frame(
                        width: 32, height: 32
                    )
                    .background(Color.card.opacity(0.48), in: Circle())
                }.buttonStyle(PressStyle()).help("Return to workspace").accessibilityLabel(
                    "Return to workspace")
                Text(model.page.rawValue).font(.system(size: 29, weight: .semibold)).tracking(-0.8)
                    .lineLimit(1).accessibilityAddTraits(.isHeader)
                if primary {
                    Text(model.folderName).lineLimit(1).truncationMode(.middle)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
                }
            } else {
                Button {
                    scopeOpen.toggle()
                } label: {
                    HStack(spacing: 9) {
                        Text(model.folderName)
                            .font(.system(size: narrow ? 30 : 34, weight: .semibold)).tracking(-1)
                            .lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold))
                    }.foregroundStyle(Color.ink)
                }
                .buttonStyle(PressStyle())
                .popover(isPresented: $scopeOpen, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(model.origin).font(.callout).foregroundStyle(Color.muted).textSelection(.enabled)
                            .lineLimit(6).truncationMode(.middle)
                        Divider()
                        Button {
                            scopeOpen = false
                            model.choose()
                        } label: {
                            Label("Choose another folder…", systemImage: "folder.badge.plus")
                        }
                        if !model.isSample {
                            Button {
                                scopeOpen = false
                                model.panel = .coverage
                            } label: {
                                Label("Scan coverage", systemImage: "info.circle")
                            }
                        }
                        Button {
                            scopeOpen = false
                            model.closeFolder()
                        } label: {
                            Label("Close folder", systemImage: "xmark.circle")
                        }
                    }.buttonStyle(PressStyle()).padding(18).frame(width: 274, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(model.folderName + " folder menu").help(model.origin)
            }
            Spacer(minLength: 0)
            if primary {
                if !model.isSample {
                    Button {
                        model.panel = .coverage
                    } label: {
                        if let report = model.report, report.skipped > 0 || !report.complete {
                            Label(
                                report.complete ? "\(report.skipped) skipped" : "Partial",
                                systemImage: "info.circle"
                            )
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.amber).lineLimit(1)
                        } else {
                            Image(systemName: "info.circle").font(.system(size: 17))
                        }
                    }.buttonStyle(PressStyle()).help("Scan coverage").accessibilityLabel("Scan coverage")
                }
                Button {
                    model.rescan()
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .medium))
                        .frame(width: 38, height: 38)
                        .background(Color.card.opacity(0.5), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.4)))
                }.buttonStyle(PressStyle()).accessibilityLabel(model.isSample ? "Reset sample" : "Rescan")
                    .help(model.isSample ? "Reset sample" : "Rescan (⌘R)")
                Button {
                    model.closeFolder()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(
                        width: 26, height: 32)
                }.buttonStyle(PressStyle()).accessibilityLabel("Close folder").help("Close folder (⇧⌘W)")
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: narrow ? 21 : 30) {
            ForEach(Page.tools) { tool in
                let active = tool == selectedTab && !auxiliary
                Button {
                    if model.page != tool || model.showingInspector { model.navigate(tool) }
                } label: {
                    VStack(spacing: 13) {
                        Text(tool.rawValue).font(
                            .system(size: narrow ? 15 : 16, weight: active ? .semibold : .regular)
                        )
                        .foregroundStyle(active ? Color.ink : Color.muted)
                        .padding(.horizontal, 2)
                        ZStack {
                            Color.clear
                            if active {
                                Capsule().fill(Color.ocean).matchedGeometryEffect(id: "section", in: cursor)
                            }
                        }.frame(height: 3)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }.buttonStyle(PressStyle()).accessibilityLabel(tool.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .animation(reduce ? nil : .spring(duration: 0.39, bounce: 0.12), value: model.page)
    }
    private var reviewBar: some View {
        let reviewing = model.page == .review
        let empty = model.selected.isEmpty
        return VStack(spacing: 0) {
            Rectangle().fill(Color.ink.opacity(0.14)).frame(height: 1)
            HStack(spacing: 11) {
                Image(systemName: empty ? "tray" : "tray.full.fill")
                    .foregroundStyle(empty ? Color.muted : Color.ocean).font(.system(size: 18))
                    .symbolEffect(.bounce, value: reduce ? 0 : model.selected.count)
                if empty {
                    Text(
                        model.eligible.isEmpty
                            ? "No eligible caches"
                            : "\(Format.size(model.eligible.reduce(0){$0+$1.bytes})) reviewable"
                    )
                    .font(.system(size: 15, weight: .medium))
                } else {
                    Text("\(model.selected.count) selected").font(.system(size: 15))
                    Text("·").foregroundStyle(Color.muted)
                    Text(Format.size(model.selectedBytes)).font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                }
                Spacer()
                if !empty, model.page != .caches {
                    Button("Edit") { model.navigate(.caches) }.actionStyle()
                }
                Button {
                    if empty && model.page == .caches {
                        model.navigate(model.eligible.isEmpty ? .large : .planner)
                    } else if reviewing && !empty {
                        model.prepare()
                    } else if empty {
                        model.navigate(.caches)
                    } else {
                        model.navigate(.review)
                    }
                } label: {
                    HStack(spacing: 9) {
                        Text(
                            empty
                                ? (model.page == .caches
                                    ? (model.eligible.isEmpty ? "See files" : "Set a target")
                                    : (model.eligible.isEmpty ? "Inspect caches" : "Choose caches"))
                                : reviewing ? (model.isSample ? "Review sample" : "Review moves") : "Review")
                        Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold))
                    }
                }.buttonStyle(PillButton()).disabled(reviewing && !empty && !model.canReview)
            }
            .padding(.horizontal, insets).frame(height: layout.height < 630 ? 65 : 78)
            .contentTransition(.numericText()).animation(
                reduce ? nil : .smooth(duration: 0.27), value: model.selectedBytes)
        }.background(Color.card.opacity(scheme == .dark ? 0.18 : 0.09))
    }
}

/// Preserve scroll positions, map breadcrumbs, filter choices and the planner's
/// draft during a scan. Releasing a scan destroys every cached tool at once.
private struct ToolStack: View {
    let model: Workspace
    let insets: CGFloat
    @State private var visited: Set<Page> = []
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var active: Page { model.page }

    var body: some View {
        ZStack {
            ForEach(Page.allCases.filter { $0 == active || visited.contains($0) }) { page in
                let visible = page == active
                let reachable = visible && !model.showingInspector && !model.active
                ScrollViewReader { proxy in
                    ScrollView {
                        screen(page, proxy)
                            .accessibilityElement(children: reachable ? .contain : .ignore)
                            .accessibilityHidden(!reachable)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(.horizontal, insets)
                            .padding(.top, page == .overview ? 9 : 19).padding(.bottom, 20)
                    }
                    .scrollIndicators(.automatic)
                    .accessibilityElement(children: reachable ? .contain : .ignore)
                    .accessibilityHidden(!reachable)
                }
                .id(page == .large ? model.fileGeneration : (page == .map ? model.mapGeneration : 0))
                .opacity(visible ? 1 : 0)
                .offset(x: visible || reduce ? 0 : (page.order < active.order ? -32 : 32))
                .allowsHitTesting(reachable).disabled(!reachable).accessibilityHidden(!reachable)
                .zIndex(visible ? 1 : 0)
                .transition(reduce ? .identity : .opacity.combined(with: .offset(x: 30)))
            }
        }.clipped()
            .animation(reduce ? nil : .smooth(duration: 0.34), value: active)
            .onChange(of: active, initial: true) { _, page in visited.insert(page) }
    }

    @ViewBuilder private func screen(_ page: Page, _ proxy: ScrollViewProxy) -> some View {
        switch page {
        case .overview: Overview(model: model)
        case .history: ActivityScreen(model: model)
        case .pins: CacheScreen(model: model, pinnedOnly: true)
        case .planner: SpacePlanner(model: model)
        case .review: ReviewScreen(model: model)
        case .caches: CacheScreen(model: model, pinnedOnly: false)
        case .large: LargeFilesScreen(model: model)
        case .map: StorageMap(model: model, scroll: proxy)
        }
    }
}

extension Page {
    fileprivate var order: Int { Self.tools.firstIndex(of: self) ?? Self.tools.count }
}
