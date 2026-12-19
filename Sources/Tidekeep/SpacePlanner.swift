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
                        Button("Edit selection in Developer") { model.navigate(.caches) }.actionStyle()
                    }
                }
            } else {
                PlannerEditor(model: model, planner: planner)
            }
        } else {
            HStack(spacing: 28) {
                PlannerGauge(goal: 5_000_000_000, selected: 0, suggested: 0, limit: 10_000_000_000)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 15) {
                    Text("Plan a cache cleanup")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(
                        "Choose a size target and see which caches could cover it. You decide what goes to Review."
                    )
                    .foregroundStyle(Color.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 20) {
                        Button("Choose folder") { model.choose() }.buttonStyle(PillButton())
                        Button("Try a sample") {
                            // The normal sample entry point opens Overview.
                            let destination = model.page
                            model.showExample()
                            model.navigate(destination)
                        }.actionStyle()
                    }
                }
                .frame(maxWidth: 400, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 295)
            .padding(25).surface()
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
                "Some selected paths can’t be included safely. Check the selection in Developer or scan again."
        }
        return nil
    }
}

private struct PlannerEditor: View {
    let model: Workspace
    let planner: Planner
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
        VStack(alignment: .leading, spacing: 17) {
            VStack(spacing: 0) {
                HStack(spacing: 24) {
                    PlannerGauge(
                        goal: goal, selected: plan.selectedBytes, suggested: plan.suggestedBytes,
                        limit: scale.bytes(at: scale.count))
                    controls(plan)
                }
                .padding(20)
                Divider()
                HStack(spacing: 20) {
                    Picker("Suggest", selection: $order) {
                        ForEach(Planner.Order.allCases, id: \.self) { entry in Text(entry.rawValue).tag(entry) }
                    }.fixedSize()
                    Picker("Last write", selection: $minimumDays) {
                        ForEach([14, 30, 60, 90, 180], id: \.self) { days in
                            Text("\(days)+ days ago").tag(days)
                        }
                    }.fixedSize()
                    Spacer(minLength: 0)
                    Text("\(model.selected.count) / \(model.moveLimit) in batch").captionStyle()
                        .monospacedDigit()
                }.padding(.horizontal, 21).padding(.vertical, 13)
                Divider()
                capacity
            }
            .surface()
            choices(plan)
            exclusions
        }
    }

    private func controls(_ plan: Planner.Plan) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle("Set a move target") {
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
                ), in: 1...Double(scale.count), step: 1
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
                            .frame(maxWidth: .infinity, minHeight: 29)
                            .background(active ? Color(hex: 0x096fce) : Color.soft, in: Capsule())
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
            status(plan).frame(minHeight: 34, alignment: .topLeading)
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

    private var capacity: some View {
        HStack(spacing: 14) {
            TileIcon(symbol: "internaldrive.fill", tint: .iris, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    model.volume.total == 0
                        ? "Free space unavailable"
                        : "\(Format.size(model.volume.available)) free at scan time · \(model.volume.name)"
                )
                .lineLimit(1).truncationMode(.middle)
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Text(
                    "The estimate counts allocated bytes. Moving files to Trash usually leaves free space unchanged."
                )
                .captionStyle().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 21).padding(.vertical, 14)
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
                        .font(.system(size: 18, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(
                        planner.eligible.isEmpty
                            ? "Choose a folder with qualifying Cargo or Python caches."
                            : "Only checked caches go to Review."
                    )
                    .captionStyle().fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !planner.eligible.isEmpty {
                    Picker("Visible caches", selection: $showAll) {
                        Text("Plan").tag(false)
                        Text("Eligible (\(planner.eligible.count))").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 172)
                    .help("Switch between the plan and all eligible caches.")
                }
                Button {
                    model.navigate(.review)
                } label: {
                    Label("Review selected (\(selected.count))", systemImage: "tray.full")
                }
                .buttonStyle(PillButton())
                .disabled(selected.isEmpty || !model.canReview)
            }
            .padding(20)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    Divider().padding(.horizontal, 20)
                    PlannerRow(model: model, item: item, suggested: suggestions.contains(item.path))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .surface()
    }

    private var exclusions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("\(Format.size(planner.eligibleBytes, digits: 2)) eligible", systemImage: "tray")
                Label("\(planner.protectedCount) protected", systemImage: "pin.fill")
                Text("\(planner.excludedCount) other exclusions")
                Spacer()
                Button("All developer caches") { model.navigate(.caches) }.actionStyle()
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
        .padding(.horizontal, 20).padding(.vertical, 15)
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

/// The dial compares allocated bytes with a move target. A solid arc represents
/// the current selection. A dashed extension previews the additional suggestions.
private struct PlannerGauge: View {
    let goal: UInt64
    let selected: UInt64
    let suggested: UInt64
    let limit: UInt64

    @AppStorage("animateWater") private var animateWater = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var appeared = false

    private var motion: Bool { animateWater && !reduceMotion }
    private var selectedPart: UInt64 { min(goal, selected) }
    private var covered: UInt64 { selectedPart + min(goal - selectedPart, suggested) }
    private var badge: String {
        if selectedPart == goal { return "Selected" }
        if covered == goal { return "In reach" }
        return "\(percent)% planned"
    }
    private var percent: Int {
        guard goal > 0 else { return 0 }
        // Use exact percentages even for goals near UInt64.max or one byte short.
        return Int(goal.dividingFullWidth(covered.multipliedFullWidth(by: 100)).quotient)
    }

    var body: some View {
        let show = appeared || !motion
        // Keep the scale fixed as the target moves. The two arcs can extend
        // past the marker because a suggestion always covers a whole cache.
        let span = Double(max(1, limit, goal))
        let solid = show ? min(1, Double(selected) / span) : 0
        let end = show ? min(1, solid + Double(suggested) / span) : 0
        let target = show ? Double(goal) / span : 0
        let tint = covered < goal ? Color.amber : suggested > 0 ? Color.lagoon : Color.ocean
        ZStack {
            graduations
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(
                        Color.muted.opacity(contrast == .increased ? 0.33 : 0.15),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round))
                Circle().trim(from: 0, to: end * 0.75)
                    .stroke(Color.lagoon.opacity(0.18), lineWidth: 14)
                Circle().trim(from: 0, to: end * 0.75)
                    .stroke(Color.lagoon.gradient, style: StrokeStyle(lineWidth: 14, dash: [8, 3]))
                Circle().trim(from: 0, to: solid * 0.75)
                    .stroke(Color.ocean.gradient, style: StrokeStyle(lineWidth: 14, lineCap: .round))
            }
            .frame(width: 166, height: 166)
            .rotationEffect(.degrees(135))

            Circle().fill(Color.card)
                .overlay(Circle().strokeBorder(Color.ink, lineWidth: 3))
                .overlay(Circle().fill(Color.ink).frame(width: 6))
                .frame(width: 20, height: 20)
                .shadow(color: Color.black.opacity(0.16), radius: 3, y: 1)
                .offset(y: -83)
                .rotationEffect(.degrees(-135 + 270 * target))

            VStack(spacing: 4) {
                Image(systemName: "sailboat.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(tint.gradient)
                    .rotationEffect(.degrees(motion ? (target - 0.5) * 10 : 0))
                    .offset(x: motion ? (target - 0.5) * 30 : 0)
                    .padding(.bottom, 4)
                Label("Move target", systemImage: "circle.circle")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.muted)
                Text(Format.size(goal, digits: 2))
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.68).frame(width: 129)
                    .contentTransition(.numericText(value: Double(goal)))
                    .animation(motion ? .snappy(duration: 0.25) : nil, value: goal)
            }
            .offset(y: -8)

            Text(badge)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit().foregroundStyle(tint)
                .contentTransition(.numericText(value: Double(percent)))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(tint.opacity(0.1), in: Capsule())
                .offset(y: 78)
        }
        .frame(width: 212, height: 212)
        .animation(motion ? .smooth(duration: 0.46) : nil, value: solid)
        .animation(motion ? .smooth(duration: 0.46) : nil, value: end)
        .animation(motion ? .snappy(duration: 0.33, extraBounce: 0.03) : nil, value: target)
        .onAppear { appeared = true }
        .transaction {
            if !motion {
                $0.animation = nil
                $0.disablesAnimations = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Allocated size to move")
        .accessibilityValue(
            "Target \(goal.formatted()) bytes, \(Format.size(selected)) selected, \(Format.size(suggested)) suggested, \(percent) percent planned"
        )
        .help("Target of \(goal.formatted()) bytes. The solid arc is selected. Dashes show suggestions.")
    }

    private var graduations: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            for tick in 0...40 {
                let major = tick.isMultiple(of: 10)
                var mark = context
                mark.rotate(by: .degrees(-135 + Double(tick) * 6.75))
                let height: CGFloat = major ? 8 : 4
                let width: CGFloat = major ? 2 : 1
                let rect = CGRect(x: -width / 2, y: -103, width: width, height: height)
                mark.fill(Path(rect), with: .color(Color.muted.opacity(major ? 0.85 : 0.45)))
            }
        }
    }
}
