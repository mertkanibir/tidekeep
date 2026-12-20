import Foundation
import Testing
import TideCore

@testable import Tidekeep

@Suite @MainActor
struct ContinuityTests {
    @Test func switchingToolsKeepsEachSearchWithoutMovingASelection() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let chosen = try #require(model.eligible.first)
        model.navigate(.caches)
        model.toggleSelection(chosen)
        model.query = "Orbit"
        model.navigate(.large)
        #expect(model.query.isEmpty)
        model.query = "water"
        model.navigate(.planner)
        model.focus.planGoal = 7_000_000_000
        model.navigate(.review)
        #expect(model.previousTool == .planner)
        model.navigate(.caches)
        #expect(model.query == "Orbit")
        model.navigate(.large)
        #expect(model.query == "water")
        #expect(model.selected == [chosen.path])
        #expect(model.focus.planGoal == 7_000_000_000)
        model.closeFolder()
        #expect(!model.isExpanded)
        #expect(model.focus.planGoal == nil)
        #expect(model.search(on: .caches).isEmpty && model.search(on: .large).isEmpty)
    }

    @Test func overviewOpensTheExactObservedFolderAndNeverASyntheticPath() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let first = try #require(model.report?.items.first)
        model.explore(Item(path: "elsewhere", bytes: 1, logical: 1, files: 1, directory: true))
        #expect(model.mapDestination == nil)
        model.explore(first)
        #expect(model.page == .map && model.mapDestination == first)
        let generation = model.mapGeneration
        model.navigate(.large)
        model.navigate(.map)
        #expect(model.mapGeneration == generation)
        model.navigate(.overview)
        model.explore(first)
        #expect(model.mapGeneration != generation)
        model.closeFolder()
        #expect(model.mapDestination == nil)
    }

    @Test func openingAnInspectorNeverStartsACleanupOrGrantsAccess() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let item = try #require(model.candidates.first)
        model.panel = .details(item)
        #expect(model.modal == nil && model.showingInspector)
        #expect(model.focus.value(for: model).bytes == item.bytes)
        // Dismissing a previous Quick Open sheet shouldn't remove the new in-place inspector.
        model.modal = nil
        #expect(model.showingInspector)
        model.navigate(.planner)
        #expect(!model.showingInspector && model.panel == nil)
        #expect(model.selection.isEmpty && !model.active)
        model.panel = .preferences
        #expect(model.modal == nil && model.showingInspector)
        model.dismissPanel()
        #expect(model.panel == nil)
    }

    @Test func supportToolsUseTheSameGlassWithAndWithoutAScan() throws {
        let model = Workspace(isolated: true)
        #expect(!model.isExpanded)
        for panel in [Panel.preferences, .quickOpen, .guide, .about, .policy] {
            model.panel = panel
            #expect(model.isExpanded && model.showingInspector && model.modal == nil)
            model.dismissPanel()
            #expect(!model.isExpanded)
        }
        model.showExample()
        model.navigate(.caches)
        model.query = "Orbit"
        model.toggleSelection(try #require(model.eligible.first))
        let selection = model.selected
        model.panel = .preferences
        model.panel = .guide
        #expect(model.fromSettings)
        model.dismissPanel()
        #expect(model.panel?.id == Panel.preferences.id)
        model.dismissPanel()
        #expect(model.page == .caches && model.query == "Orbit" && model.selected == selection)
        model.navigate(.review)
        model.prepare()
        #expect(!model.showingInspector && model.modal?.placement == .approval)
        model.modal = nil
        #expect(model.panel == nil && model.selected == selection && !model.active)
    }

    @Test func quickOpenBackRestoresTheQueryAndCursorWithinThisScan() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        model.panel = .quickOpen
        model.quickQuery = "Orbit"
        var matches = QuickOpenIndex(report: model.report).results(for: model.quickQuery)
        matches.move(down: true)
        model.quickCursor = matches.cursor
        let destination = try #require(matches.selected)
        destination.open(in: model)
        #expect(model.fromQuickOpen)
        model.dismissPanel()
        #expect(model.panel?.id == Panel.quickOpen.id)
        var reopened = QuickOpenIndex(report: model.report).results(for: model.quickQuery)
        reopened.restore(model.quickCursor)
        #expect(reopened.selected == destination && model.quickCursor == 1)
        reopened.restore(999)
        #expect(reopened.cursor == 0)
        model.dismissPanel()
        model.closeFolder()
        #expect(model.quickQuery.isEmpty && model.quickCursor == 0 && !model.isExpanded)
    }

    @Test func lookingThroughSearchMatchesLeavesThePlanUntouched() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let chosen = try #require(model.eligible.first)
        model.toggleSelection(chosen)
        model.navigate(.planner)
        model.focus.planGoal = 8_000_000_000
        model.focus.projected = 8_600_000_000
        model.panel = .quickOpen
        var matches = QuickOpenIndex(report: model.report).results(for: "Orbit")
        for size: UInt64 in [2_400_000_000, 1_100_000_000, 255_000_000] {
            model.previewResult(matches.selected)
            #expect(model.focus.value(for: model).bytes == size)
            matches.move(down: true)
        }
        model.dismissPanel()
        // An outgoing row can send one last hover event during the transition.
        model.previewResult(matches.selected)
        #expect(model.focus.quickMatch == nil && model.focus.value(for: model).bytes == 8_000_000_000)
        #expect(model.selected == [chosen.path] && model.focus.projected == 8_600_000_000)
    }

    @Test func reviewBarRequiresSeparateInspectionAndApproval() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let choose = model.footerAction
        model.runFooterAction(choose)
        #expect(model.page == .caches && model.panel == nil)
        model.toggleSelection(try #require(model.eligible.first))
        model.runFooterAction(choose)
        #expect(model.page == .caches && model.panel == nil)
        model.runFooterAction(model.footerAction)
        #expect(model.page == .review && model.modal == nil && !model.active)
        model.runFooterAction(model.footerAction)
        #expect(model.modal?.placement == .approval && model.result == nil && !model.active)
        model.modal = nil
        model.closeFolder()
        model.runFooterAction(choose)
        #expect(!model.isExpanded && model.panel == nil && model.selected.isEmpty)
    }

    @Test func gaugeAlwaysExplainsTheVisibleMeasurement() throws {
        let model = Workspace(isolated: true)
        let initial = model.focus.value(for: model)
        #expect(initial.label == "Available")
        #expect(initial.bytes == model.volume.available)
        model.showExample()
        let report = try #require(model.report)
        #expect(model.focus.value(for: model).bytes == report.bytes)
        model.focus.inspect(.overview, "A", 123, of: 500, inside: true)
        model.focus.inspect(.overview, "B", 420, of: 500, inside: true)
        model.focus.inspect(.overview, "A", 123, of: 500, inside: false)
        #expect(model.focus.value(for: model).label == "B")
        model.navigate(.caches)
        #expect(model.focus.preview == nil)
        let chosen = try #require(model.eligible.first)
        model.toggleSelection(chosen)
        #expect(model.focus.value(for: model).bytes == chosen.bytes)
        model.toggleProtection(chosen)
        #expect(model.selected.isEmpty)
        model.navigate(.review)
        #expect(model.focus.value(for: model).bytes == 0)
        model.navigate(.pins)
        #expect(model.focus.value(for: model).bytes >= chosen.bytes)
        model.navigate(.planner)
        model.focus.planGoal = 5_000_000
        model.focus.projected = 8_000_000
        #expect(model.focus.value(for: model).ratio == 0.625)
        #expect(model.selected.isEmpty)
    }

    @Test func fluidGeometryClearsTheTopBarPanelAndFooter() {
        for width in [970.0, 1024, 1160, 1280, 1440, 1720, 2150, 3000] {
            for height in [650.0, 700, 785, 990, 1300] {
                for open in [true, false] {
                    let layout = StageLayout(size: CGSize(width: width, height: height), open: open)
                    let outer = layout.diameter * 0.59
                    #expect(layout.anchorX - outer > 0)
                    #expect(layout.anchorY - outer > layout.top)
                    #expect(layout.readoutY + 150 < height)
                    if open {
                        #expect(layout.anchorX + outer < layout.left)
                        #expect(layout.left + layout.width + layout.edge <= width + 1)
                    }
                }
            }
        }
    }
}
