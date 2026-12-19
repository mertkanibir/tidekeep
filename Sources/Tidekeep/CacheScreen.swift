import SwiftUI
import TideCore

struct FilterField: View {
    @Binding var text: String
    var placeholder = "Search paths"
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField(placeholder, text: $text).textFieldStyle(.plain)
                .focused($focused).accessibilityLabel(placeholder)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel("Clear search")
            }
        }.padding(.horizontal, 11).frame(height: 32)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(focused ? Color.ocean : Color.line) }
            .frame(maxWidth: 270)
    }
}

private enum StatusFilter: String, CaseIterable {
    case all = "All"
    case eligible = "Reviewable"
    case inspect = "Inspect only"
}
private enum CacheOrder: String, CaseIterable {
    case size = "Largest"
    case age = "Oldest"
    case name = "Project"
}

struct CacheScreen: View {
    @Bindable var model: Workspace
    let pinnedOnly: Bool
    @State private var filter = StatusFilter.all
    @State private var order = CacheOrder.size
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var entries: [Candidate] {
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = model.candidates.filter { item in
            let pinned = model.protected.contains(item.path)
            if pinnedOnly && !pinned { return false }
            let allowed = model.canReview && item.eligible && !pinned
            guard filter == .all || (filter == .eligible ? allowed : !allowed) else { return false }
            return q.isEmpty || item.path.localizedCaseInsensitiveContains(q)
                || ToolKind(item.kind).title.localizedCaseInsensitiveContains(q)
                || item.project.localizedCaseInsensitiveContains(q)
        }
        switch order {
        case .size: return items
        case .age: return items.sorted { $0.modified < $1.modified }
        case .name: return items.sorted { $0.project.localizedStandardCompare($1.project) == .orderedAscending }
        }
    }

    var body: some View {
        if model.report == nil || model.candidates.isEmpty || (pinnedOnly && model.protected.isEmpty) {
            empty
        } else {
            let matches = entries
            VStack(alignment: .leading, spacing: 17) {
                if pinnedOnly {
                    Note(
                        symbol: "pin.fill",
                        text: model.isSample
                            ? "Sample pins disappear when you close the walkthrough."
                            : "Pins exclude these caches from cleanup. They’re saved on this Mac as hashes of paths and file identities."
                    )
                } else {
                    HStack(spacing: 14) {
                        TileIcon(symbol: "shield.lefthalf.filled", tint: .lagoon, size: 43)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(
                                model.selected.isEmpty
                                    ? "Select caches to review" : "\(Format.size(model.selectedBytes)) selected"
                            ).font(.headline)
                            Text("Recognized Cargo and CPython caches must be unchanged for at least 14 days.")
                                .captionStyle().fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button {
                            model.navigate(.review)
                        } label: {
                            Text("Review (\(model.selected.count))")
                        }.buttonStyle(PillButton()).disabled(model.selected.isEmpty)
                    }.padding(18).surface()
                    if !model.canReview {
                        Note(
                            symbol: "exclamationmark.triangle",
                            text:
                                !model.journalAvailable || !model.pinStoreAvailable
                                ? "Local safety records are unavailable. Review is disabled."
                                : "This scan is incomplete. Try a smaller folder to enable review.",
                            tint: .amber)
                    }
                }
                HStack(spacing: 14) {
                    FilterField(text: $model.query, placeholder: "Search project or cache")
                    Spacer(minLength: 0)
                    if !pinnedOnly {
                        Picker("Status", selection: $filter) {
                            ForEach(StatusFilter.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    }
                    Picker("Sort", selection: $order) {
                        ForEach(CacheOrder.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                    }.labelsHidden().frame(width: 100)
                }
                VStack(spacing: 0) {
                    HStack {
                        Text("\(matches.count) \(matches.count == 1 ? "cache" : "caches")")
                        Spacer()
                        Text("\(Format.size(matches.reduce(0) { $0+$1.bytes })) allocated")
                    }.font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.muted)
                        .padding(.horizontal, 20).frame(height: 43)
                    Divider()
                    if matches.isEmpty {
                        Text("No results for this search and filter.").captionStyle().padding(38)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { item in
                            CacheLine(model: model, item: item)
                            if item.id != matches.last?.id { Divider().padding(.leading, 20) }
                        }
                    }
                }.surface()
                Note(
                    text:
                        "Choose a row to see its path, evidence and rebuild impact. Pin a cache to prevent selection."
                )
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if pinnedOnly {
            EmptyPanel(
                model: model, symbol: "pin.fill", title: "No protected caches in this view",
                description: model.savedCount == 0
                    ? "Pin an active cache in Developer to keep it out of cleanup plans."
                    : "\(model.savedCount) saved protections. Scan the original folder to see the matching caches."
            )
        } else if model.report == nil {
            EmptyPanel(
                model: model, symbol: "terminal.fill", title: "Find developer caches",
                description:
                    "Choose a projects folder or Xcode’s DerivedData to review recognized build output.")
        } else {
            EmptyPanel(
                model: model, symbol: "checkmark.seal.fill", title: "No recognized build caches",
                description:
                    "Tidekeep only reports known layouts. Try the project’s parent folder or inspect the storage map."
            )
        }
    }
}

private struct CacheLine: View {
    let model: Workspace
    let item: Candidate
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hover = false
    private var tool: ToolKind { ToolKind(item.kind) }
    private var pinned: Bool { model.protected.contains(item.path) }
    private var inherited: Bool { model.pinCoverage.inheritedPaths.contains(item.path) }
    private var selected: Bool { model.selected.contains(item.path) }
    private var ready: Bool { item.eligible && !pinned && model.canReview }

    var body: some View {
        HStack(spacing: 13) {
            Button {
                model.toggleSelection(item)
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(selected ? Color.ocean : Color.muted.opacity(ready ? 0.7 : 0.24))
                    .contentTransition(.symbolEffect(.replace))
            }.buttonStyle(PressStyle()).disabled(!ready)
                .help(ready ? "Select for review" : pinned ? "Protected" : item.reason)
                .accessibilityLabel(selected ? "Deselect \(item.path)" : "Select \(item.path)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            Button {
                model.panel = .details(item)
            } label: {
                HStack(spacing: 13) {
                    TileIcon(symbol: tool.symbol, tint: tool.color)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(item.project).font(.system(size: 14, weight: .semibold))
                                .lineLimit(1).truncationMode(.middle)
                            Text(tool.title).captionStyle().lineLimit(1)
                        }
                        Text(item.path).font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Tag(
                        text: pinned ? "Protected" : ready ? "Reviewable" : "Inspect",
                        tint: pinned ? .iris : ready ? .lagoon : .muted)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(Format.size(item.bytes)).font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                        Text(Format.age(item.modified)).captionStyle()
                    }.frame(width: 91, alignment: .trailing)
                }.multilineTextAlignment(.leading)
            }.buttonStyle(PressStyle()).help(item.path)
            Button {
                model.toggleProtection(item)
            } label: {
                Image(systemName: inherited ? "lock.fill" : pinned ? "pin.fill" : "pin")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(pinned ? Color.iris : Color.muted)
                    .frame(width: 30, height: 32)
                    .symbolEffect(.bounce, value: pinned)
            }.buttonStyle(PressStyle()).help(
                inherited ? "Protected by an enclosing folder" : pinned ? "Remove protection" : "Protect cache"
            )
            .accessibilityLabel("\(pinned ? "Unpin" : "Pin") \(item.path)")
            .disabled(inherited || (!model.pinStoreAvailable && !model.isSample))
        }
        .padding(.horizontal, 17).frame(height: 74)
        .background(selected ? Color.ocean.opacity(0.08) : hover ? Color.soft.opacity(0.48) : Color.clear)
        .onHover { hover = $0 }
        .animation(reduce ? nil : .snappy(duration: 0.2), value: selected)
    }
}
