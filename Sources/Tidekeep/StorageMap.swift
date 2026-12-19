import SwiftUI
import TideCore

private enum MapStyle: String, CaseIterable {
    case rings = "Ring"
    case tiles = "Treemap"
}

struct StorageMap: View {
    let model: Workspace
    private let scroll: ScrollViewProxy?

    init(model: Workspace, scroll: ScrollViewProxy? = nil) {
        self.model = model
        self.scroll = scroll
    }

    private struct Request: Identifiable {
        let id = UUID()
        let item: Item
        let session: Date?
    }

    private enum Focus { case folder, cancel, failure }

    @State private var trail = MapTrail()
    @State private var pending: Request?
    @State private var issue: String?
    @State private var hover: Int?
    @State private var selected: Int?
    @State private var style: MapStyle = .tiles
    @Namespace private var top
    @AccessibilityFocusState private var focused: Focus?
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        if let report = model.report {
            let bytes = trail.current?.bytes ?? report.bytes
            let items = trail.current?.items ?? report.items
            let slices = StorageSlice.slices(items, total: bytes)
            let request = pending
            VStack(alignment: .leading, spacing: 15) {
                header.id(top)
                if let request {
                    progress(request)
                } else if let issue {
                    HStack(spacing: 12) {
                        Note(symbol: "exclamationmark.circle", text: issue, tint: .amber)
                            .accessibilityFocused($focused, equals: .failure)
                        Button("Dismiss") { self.issue = nil }.actionStyle()
                    }
                    .padding(13).surface(14)
                }
                if let level = trail.current, level.bytes != level.folder.bytes {
                    Note(
                        symbol: "link",
                        text:
                            "The parent scan counted \(Format.size(level.folder.bytes)) here. Hard links and changes since the scan can affect the total."
                    )
                }
                if slices.isEmpty {
                    Note(symbol: "circle.dotted", text: "There are no measured file blocks in this folder.")
                        .padding(.vertical, 4)
                } else {
                    chart(slices, bytes: bytes)
                        .disabled(request != nil).allowsHitTesting(request == nil)
                }
                if !items.isEmpty {
                    allocation(items, slices: slices, bytes: bytes)
                        .disabled(request != nil)
                }
            }
            .onAppear {
                if let entry = model.mapDestination, trail.current == nil { enter(entry) }
            }
            .onChange(of: trail.path, initial: true) { _, _ in
                if let current = trail.current {
                    model.focus.mapLevel = .init(
                        bytes: current.bytes, label: current.title, maximum: report.bytes)
                } else {
                    model.focus.mapLevel = nil
                }
            }
            .onChange(of: hover ?? selected) { _, newValue in
                guard model.page == .map else { return }
                if let current = slices.first(where: { $0.id == newValue }) {
                    model.focus.inspect(.map, label(current), current.bytes, of: bytes, inside: true)
                } else {
                    model.focus.clearPreview()
                }
            }
            .task(id: request?.id) {
                if let request { await inspect(request) }
            }
            .onChange(of: model.active || model.choosing || model.stale || model.page != .map) { _, busy in
                if busy { pending = nil }
            }
            .onDisappear { pending = nil }
        } else {
            EmptyPanel(
                model: model, symbol: "chart.pie.fill", title: "See where the space goes",
                description: "Scan a folder to compare its largest entries and explore the folders inside.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                MapBreadcrumbs(
                    root: model.origin, title: model.folderName, trail: trail, goUp: goUp, goBack: back)
                Spacer(minLength: 0)
                TideSwitch("Map style", choices: MapStyle.allCases, value: $style) { $0.rawValue }
            }
            if !model.isSample || trail.current != nil {
                let path =
                    trail.path.isEmpty ? model.origin : ExplorerPath.full(root: model.origin, path: trail.path)
                HStack(spacing: 10) {
                    Text(path).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(path)
                        .accessibilityFocused($focused, equals: .folder)
                    Spacer(minLength: 0)
                    if let skipped = trail.current?.skipped {
                        if skipped > 0 {
                            Text("\(skipped.formatted()) skipped").fixedSize().foregroundStyle(Color.amber)
                        }
                        Label("Measured here", systemImage: "waveform.path.ecg")
                            .fixedSize().foregroundStyle(Color.lagoon)
                            .help(
                                "Links are counted once within this folder. The total may differ from the original scan."
                            )
                    }
                }
                .captionStyle()
            }
        }
    }

    private func progress(_ request: Request) -> some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Measuring \(trail.title(request.item))").fontWeight(.semibold)
                    .lineLimit(1).truncationMode(.middle)
                Text("Reading folder metadata only").captionStyle()
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Cancel") { pending = nil }.keyboardShortcut(.cancelAction)
                .accessibilityFocused($focused, equals: .cancel)
        }
        .padding(13).surface(14)
    }

    private func allocation(_ items: [Item], slices: [StorageSlice], bytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("By allocation") {
                Text(items.count == 1 ? "1 entry" : "Largest \(items.count) entries").captionStyle()
            }
            LazyVStack(spacing: 2) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let color = index < slices.count ? Color.plot[index] : Color.plot.last ?? Color.muted
                    MapAllocationRow(
                        model: model, item: item, name: trail.title(item),
                        path: trail.relativePath(item), total: bytes, tint: color,
                        enters: canEnter(item)
                    ) { enter(item) }
                    .onHover { inside in
                        guard model.page == .map, !model.showingInspector else { return }
                        if let slice = slices.first(where: { $0.item == item }) {
                            if inside { hover = slice.id } else if hover == slice.id { hover = nil }
                        } else {
                            model.focus.inspect(.map, trail.title(item), item.bytes, of: bytes, inside: inside)
                        }
                    }
                }
            }
            .id(trail.path)
        }
        .padding(.vertical, 4)
    }

    private func canEnter(_ item: Item) -> Bool {
        item.directory && (!item.children.isEmpty || (!model.isSample && !model.stale))
    }

    private func enter(_ item: Item) {
        guard canEnter(item), pending == nil, model.page == .map, !model.active, !model.choosing,
            let rows = trail.current?.items ?? model.report?.items,
            rows.contains(where: { $0.path.utf8.elementsEqual(item.path.utf8) && $0.inode == item.inode })
        else { return }
        if !item.children.isEmpty {
            navigate { trail.enter(item) }
        } else {
            scroll?.scrollTo(top, anchor: .top)
            issue = nil
            pending = Request(item: item, session: model.scannedAt)
            focused = .cancel
        }
    }

    private func inspect(_ request: Request) async {
        guard pending?.id == request.id else { return }
        defer { if pending?.id == request.id { pending = nil } }
        guard request.session == model.scannedAt else { return }
        do {
            let detail = try await model.inspectSubfolder(
                trail.relativePath(request.item), breadcrumbs: trail.breadcrumbs(including: request.item)
            )
            try Task.checkCancellation()
            guard pending?.id == request.id, request.session == model.scannedAt,
                model.page == .map, !model.choosing
            else { return }
            navigate { trail.enter(request.item, measured: detail) }
        } catch {
            guard pending?.id == request.id, request.session == model.scannedAt else { return }
            if !(error is CancellationError), !Task.isCancelled {
                issue = error.localizedDescription
                focused = .failure
            }
        }
    }

    // SwiftUI can keep the first registered shortcut closure after the breadcrumb
    // value changes. Resolve the parent from live State at key-down.
    private func goUp() {
        guard !trail.levels.isEmpty else { return }
        navigate { trail.returnToParent() }
    }

    private func back(_ depth: Int) {
        navigate { trail.returnTo(depth) }
    }

    private func navigate(_ change: () -> Void) {
        scroll?.scrollTo(top, anchor: .top)
        withAnimation(reduce ? nil : .spring(duration: 0.38, bounce: 0.10)) {
            pending = nil
            issue = nil
            hover = nil
            selected = nil
            change()
        }
        focused = .folder
    }

    private func pick(_ slice: StorageSlice) {
        if let item = slice.item, canEnter(item) {
            enter(item)
        } else {
            selected = selected == slice.id ? nil : slice.id
        }
    }

    private func chart(_ slices: [StorageSlice], bytes: UInt64) -> some View {
        let focus = hover ?? selected
        let highlight = slices.first { $0.id == focus }
        return VStack(spacing: 16) {
            HStack(spacing: 16) {
                MapPlot(
                    slices: slices, total: bytes, rings: style == .rings, highlight: highlight,
                    hover: $hover, label: label, pick: pick
                )
                .frame(maxWidth: .infinity).frame(height: 280)
                .id(trail.path + "/" + style.rawValue)
                .transition(reduce ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
                VStack(spacing: 5) {
                    ForEach(slices) { slice in
                        legend(slice, active: slice.id == focus)
                    }
                }
                .frame(minWidth: 204, maxWidth: 268)
            }
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up").foregroundStyle(Color.ocean)
                if let highlight {
                    let path = highlight.item.map(fullPath) ?? "Remaining entries"
                    Text(path).lineLimit(1).truncationMode(.middle).help(path)
                    Spacer()
                    Text(highlight.fraction.formatted(.percent.precision(.fractionLength(1))))
                        .fontWeight(.semibold).monospacedDigit()
                } else {
                    Text(hint(slices))
                    Spacer()
                    Text("\(Format.size(bytes)) allocated").monospacedDigit().fixedSize()
                }
            }
            .captionStyle()
        }
        .padding(.vertical, 4)
        .animation(reduce ? nil : .snappy(duration: 0.24), value: focus)
        .animation(reduce ? nil : .smooth(duration: 0.32), value: style)
    }

    private func hint(_ slices: [StorageSlice]) -> String {
        let folders = slices.compactMap(\.item).filter { canEnter($0) }
        if folders.isEmpty { return "Select a segment to see its share." }
        if folders.contains(where: { $0.children.isEmpty }) {
            return "Open a folder to measure its contents in read-only mode."
        }
        return "Select a folder to explore its contents."
    }

    private func legend(_ slice: StorageSlice, active: Bool) -> some View {
        let enters = slice.item.map(canEnter) == true
        let measures = enters && slice.item?.children.isEmpty == true
        return Button {
            pick(slice)
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Color.plot[slice.id]).frame(width: 10, height: 10)
                Text(label(slice)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 5)
                Text(Format.size(slice.bytes)).monospacedDigit().fontWeight(.medium)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.muted)
                    .opacity(enters ? 1 : 0)
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(active ? Color.soft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(PressStyle())
        .onHover { inside in
            if inside { hover = slice.id } else if hover == slice.id { hover = nil }
        }
        .help(slice.item.map(fullPath) ?? "Remaining entries")
        .accessibilityLabel(label(slice))
        .accessibilityValue(
            Format.size(slice.bytes) + ", " + slice.fraction.formatted(.percent.precision(.fractionLength(1)))
        )
        .accessibilityHint(
            measures
                ? "Measure this folder in read-only mode"
                : enters ? "Explore folder contents" : "Highlight this segment"
        )
        .accessibilityAddTraits(selected == slice.id ? .isSelected : [])
    }

    private func fullPath(_ item: Item) -> String {
        ExplorerPath.full(root: model.origin, path: trail.relativePath(item))
    }

    private func label(_ slice: StorageSlice) -> String {
        slice.item.map(trail.title) ?? "Other"
    }
}

struct RevealButton: View {
    let model: Workspace
    let path: String
    var body: some View {
        Button {
            model.reveal(path)
        } label: {
            Image(systemName: "magnifyingglass").frame(width: 24, height: 24)
        }.buttonStyle(PressStyle()).disabled(model.isSample)
            .foregroundStyle(Color.muted).help("Reveal in Finder").accessibilityLabel(
                "Reveal \(path) in Finder")
    }
}
