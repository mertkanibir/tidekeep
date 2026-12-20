import SwiftUI
import TideCore

/// Uses the current scan only. Editing a goal never changes the workspace selection.
struct SpacePlanner: View {
    let model: Workspace

    var body: some View {
        if let report = model.report {
            // Keep eligibility and sorting outside the slider's update path.
            let planner = Planner(
                report: report, selected: model.selected,
                protectedPaths: model.protected, canReview: model.canReview)
            if let issue = issue(report, planner) {
                VStack(spacing: 16) {
                    EmptyPanel(
                        model: model, symbol: "shield.lefthalf.filled",
                        title: "Planning unavailable", description: issue)
                    if planner.hasInvalidSelection && model.canReview {
                        Button("Edit selection in Caches") { model.navigate(.caches) }.actionStyle()
                    }
                }
            } else {
                PlannerEditor(model: model, planner: planner)
            }
        } else {
            EmptyPanel(
                model: model, symbol: "target", title: "Plan a cache cleanup",
                description:
                    "Choose a folder to compare ways to reach an allocation goal, or try the sample projects.")
        }
    }

    private func issue(_ report: ScanReport, _ planner: Planner) -> String? {
        if !report.complete || report.status != "ok" {
            return "This scan is incomplete. Try scanning a smaller project folder."
        }
        if model.active { return "Wait for the current task to finish." }
        if !model.canReview {
            return "Review is unavailable. Check local safety records and folder access before planning a move."
        }
        if planner.overflowed { return "Tidekeep couldn’t verify the total size. Try a smaller folder." }
        if planner.hasInvalidSelection {
            return
                "Some selected paths can’t be included safely. Check the selection in Caches or scan again."
        }
        return nil
    }
}

private struct PlannerEditor: View {
    let model: Workspace
    let planner: Planner
    @Environment(\.compactStage) private var compact
    @State private var scale: Planner.Scale
    @State private var goal: UInt64
    @State private var editing = false
    @State private var showAll = false
    @State private var order = Planner.Order.fewest
    @State private var minimumDays = 14
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("animateWater") private var animate = true

    init(model: Workspace, planner: Planner) {
        self.model = model
        self.planner = planner
        // Keep the target steady when a pin changes the eligible total.
        let range = Planner.Scale(eligibleBytes: planner.eligibleBytes)
        _scale = State(initialValue: range)
        _goal = State(initialValue: range.defaultBytes)
    }

    var body: some View {
        let plan = planner.plan(
            goalBytes: goal, maximumCount: model.moveLimit, minimumDays: minimumDays, order: order)
        VStack(alignment: .leading, spacing: compact ? 10 : 17) {
            controls(plan)
            HStack(spacing: 12) {
                TideMenu(
                    label: "Sort suggestions", choices: Planner.Order.allCases, value: $order,
                    title: { $0.rawValue })
                TideMenu(
                    label: "Minimum age", choices: [14, 30, 60, 90, 180], value: $minimumDays,
                    title: { "\($0)+ days ago" })
                Spacer()
                Text("\(model.selected.count) of \(model.moveLimit) in batch").captionStyle().monospacedDigit()
            }
            Divider().opacity(0.52)
            choices(plan)
            exclusions
            Note(symbol: "trash", text: "Trash still uses disk space. The target measures allocation to move.")
        }
        .onChange(of: plan, initial: true) { _, next in
            model.focus.planGoal = next.goalBytes
            model.focus.projected = next.totalBytes
        }
    }

    private func controls(_ plan: Planner.Plan) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 13) {
            SectionTitle("Move target · \(Format.size(goal,digits:2))") {
                Button {
                    editing = true
                } label: {
                    Label("Custom…", systemImage: "pencil")
                }
                .actionStyle()
                .popover(isPresented: $editing) {
                    TargetEntry(goal: goal, locale: locale) { value in
                        let range = Planner.Scale(eligibleBytes: planner.eligibleBytes)
                        let target = value ?? range.defaultBytes
                        scale =
                            target > range.bytes(at: range.count)
                            ? Planner.Scale(eligibleBytes: target) : range
                        goal = target
                        editing = false
                    }
                }
            }
            Slider(
                value: Binding(
                    get: { Double(scale.index(for: goal)) },
                    set: { goal = scale.bytes(at: Int($0.rounded())) }
                ), in: 1...Double(scale.count)
            ) {
                Text("Target allocation to move")
            }
            .labelsHidden()
            .accessibilityLabel("Move target")
            .accessibilityValue("\(goal.formatted()) allocated bytes")
            .help(
                "Adjust the target in \(Format.size(scale.stepBytes, digits: 2)) steps or enter a custom amount."
            )
            HStack(spacing: 8) {
                ForEach(scale.presets, id: \.self) { value in
                    let active = value == goal
                    Button {
                        goal = value
                    } label: {
                        Text(Format.size(value, digits: 2))
                            .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(active ? Color.white : Color.ink)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(active ? Color.violet : Color.soft.opacity(0.75), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Divider()
            HStack(spacing: 8) {
                amount("Selected", plan.selectedBytes, "checkmark.circle.fill", .ocean)
                amount("Suggested", plan.suggestedBytes, "plus.circle.dashed", .lagoon)
                amount("Est. to move", plan.totalBytes, "tray.full", .ink)
            }
            .animation(animate && !reduce ? .snappy(duration: 0.26) : nil, value: plan.selectedBytes)
            .animation(animate && !reduce ? .snappy(duration: 0.26) : nil, value: plan.suggestedBytes)
            status(plan).frame(minHeight: compact ? 19 : 34, alignment: .topLeading)
        }
    }

    private func amount(_ title: String, _ bytes: UInt64, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .medium))
            Text(Format.size(bytes)).font(.system(size: 19, weight: .bold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText(value: Double(bytes)))
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .help("\(bytes.formatted()) allocated bytes")
    }

    @ViewBuilder private func status(_ plan: Planner.Plan) -> some View {
        if planner.eligibleBytes == 0 {
            Note(
                symbol: "exclamationmark.triangle",
                text: "No eligible allocation in this scan. Try a different project folder.", tint: .amber)
        } else if plan.hitBatchLimit {
            Note(
                symbol: "clock",
                text:
                    "\(Format.size(plan.shortfallBytes, digits: 2)) short with this batch limit. Try fewer, larger folders.",
                tint: .amber)
        } else if !plan.meetsGoal && plan.ageExcludedCount > 0 {
            Note(
                symbol: "calendar",
                text:
                    "\(Format.size(plan.shortfallBytes, digits: 2)) short. The age filter excluded \(plan.ageExcludedCount) additional caches. Your existing choices are unchanged.",
                tint: .amber)
        } else if !plan.meetsGoal {
            Note(
                symbol: "exclamationmark.triangle",
                text:
                    "\(Format.size(plan.shortfallBytes, digits: 2)) short. Only \(Format.size(planner.eligibleBytes, digits: 2)) is eligible in this scan.",
                tint: .amber)
        } else if plan.suggestions.isEmpty {
            let excess = plan.selectedBytes - goal
            Note(
                symbol: "checkmark.circle",
                text: excess == 0
                    ? "Your selection matches the target."
                    : "Your selection is \(Format.size(excess, digits: 2)) over the target.", tint: .ocean)
        } else {
            let excess = plan.totalBytes - goal
            Note(
                symbol: "scope",
                text: excess == 0
                    ? "This plan matches your target."
                    : "Whole caches put this plan \(Format.size(excess, digits: 2)) over your target.",
                tint: .lagoon)
        }
    }

    private func choices(_ plan: Planner.Plan) -> some View {
        let selected = model.selected
        let suggestions = Set(plan.suggestions.map(\.path))
        // Keep the same path under the pointer when a suggestion becomes a selection.
        let items =
            showAll
            ? planner.eligible
            : planner.eligible.filter {
                selected.contains($0.path) || suggestions.contains($0.path)
            }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(planner.eligible.isEmpty ? "No eligible caches" : "Choose caches")
                        .font(.system(size: 18, weight: .bold, design: .rounded)).accessibilityAddTraits(
                            .isHeader)
                    Text(
                        planner.eligible.isEmpty
                            ? "Choose a folder with qualifying Cargo or Python caches."
                            : "Only checked caches go to Review."
                    )
                    .captionStyle().fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !planner.eligible.isEmpty {
                    TideSwitch("Visible caches", choices: [false, true], value: $showAll) {
                        $0 ? "Eligible (\(planner.eligible.count))" : "Plan"
                    }
                }
            }.padding(.bottom, compact ? 7 : 12)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    Divider().padding(.horizontal, 20)
                    PlannerRow(model: model, item: item, suggested: suggestions.contains(item.path))
                }
            }
        }

    }

    private var exclusions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("\(Format.size(planner.eligibleBytes, digits: 2)) eligible", systemImage: "tray")
                Label("\(planner.protectedCount) protected", systemImage: "pin.fill")
                Text("\(planner.excludedCount) other exclusions")
                Spacer()
                Button("All caches") { model.navigate(.caches) }.actionStyle()
            }
            DisclosureGroup("How Tidekeep suggests caches") {
                VStack(alignment: .leading, spacing: 9) {
                    Note(
                        symbol: "shield",
                        text:
                            "Only eligible Cargo or Python caches unchanged for at least 14 days can qualify. Open a project row for its full path and pin controls."
                    )
                    Note(
                        symbol: "scope",
                        text:
                            "The age filter and ordering affect suggestions only. Existing choices always count first. Fewest folders uses the smallest final cache that covers the gap."
                    )
                    Note(
                        symbol: "square.stack.3d.up",
                        text: "Shared blocks can affect the estimate. Moving caches may slow your next build.")
                }.padding(.top, 9)
            }
        }.captionStyle().padding(.horizontal, 4)
    }
}

private struct PlannerRow: View {
    let model: Workspace
    let item: Candidate
    let suggested: Bool
    @AppStorage("animateWater") private var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var selected: Bool { model.selected.contains(item.path) }

    var body: some View {
        HStack(spacing: 13) {
            Toggle(
                isOn: Binding(
                    get: { selected },
                    set: { on in
                        if on != selected { model.toggleSelection(item) }
                    })
            ) {
                Text("Select \(item.path) for review")
            }
            .toggleStyle(.checkbox).labelsHidden().controlSize(.large)
            .disabled(!selected && model.selected.count >= model.moveLimit)
            .help(selected ? "Remove from review" : "Select for review")
            Button {
                model.panel = .details(item)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.project).font(.system(size: 14, weight: .semibold))
                        Text(item.path).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(
                            Color.muted)
                    }
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    Tag(
                        text: selected ? "Selected" : suggested ? "Suggested" : "Eligible",
                        symbol: selected
                            ? "checkmark.circle.fill" : suggested ? "plus.circle.dashed" : "circle",
                        tint: selected ? .ocean : suggested ? .lagoon : .muted)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(Format.size(item.bytes)).fontWeight(.semibold).monospacedDigit()
                        Text(Format.age(item.modified)).captionStyle()
                    }
                    .frame(minWidth: 91, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle()).help(item.path)
            .accessibilityHint("Show the full path, cache details and pin controls.")
        }
        .padding(.horizontal, 2).padding(.vertical, 14)
        .overlay(alignment: .leading) {
            Capsule().fill(Color.ocean).frame(width: 4, height: 36)
                .opacity(selected ? 1 : 0)
                .scaleEffect(y: selected || reduce || !animate ? 1 : 0.2)
                .accessibilityHidden(true)
        }
        .animation(animate && !reduce ? .snappy(duration: 0.22) : nil, value: selected)
    }
}

private struct TargetEntry: View {
    let locale: Locale
    let apply: (UInt64?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var unit: Planner.Unit
    @FocusState private var focused: Bool

    init(goal: UInt64, locale: Locale, apply: @escaping (UInt64?) -> Void) {
        self.locale = locale
        self.apply = apply
        let unit = Planner.Unit.suggested(for: goal)
        _unit = State(initialValue: unit)
        _text = State(initialValue: unit.text(for: goal, locale: locale))
    }

    var body: some View {
        let bytes = unit.bytes(from: text, locale: locale)
        VStack(alignment: .leading, spacing: 13) {
            Text("Custom move target").font(.headline)
            HStack {
                TextField("Amount", text: $text)
                    .focused($focused).monospacedDigit()
                    .onSubmit { if let bytes { apply(bytes) } }
                Picker("Unit", selection: $unit) {
                    ForEach(Planner.Unit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 74)
            }
            if let bytes {
                Text("\(bytes.formatted()) allocated \(bytes == 1 ? "byte" : "bytes")")
                    .captionStyle().monospacedDigit()
            } else {
                Text("Enter a positive amount in whole bytes without grouping separators.")
                    .font(.callout).foregroundStyle(Color.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Reset") { apply(nil) }.actionStyle()
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set target") { if let bytes { apply(bytes) } }
                    .keyboardShortcut(.defaultAction).disabled(bytes == nil)
            }
        }
        .frame(width: 300).padding(18).onAppear { focused = true }
    }
}
