import Foundation
import Testing
import TideCore

@testable import Tidekeep

@Suite @MainActor
struct WorkspaceTests {
    private func draft(_ model: Workspace) throws -> Approval {
        model.prepare()
        guard case .confirmation(let item) = model.panel else { throw CleanupError.empty }
        #expect(item.plan == nil)
        return item
    }

    private func waitForJob(_ model: Workspace) async throws {
        for _ in 0..<100 where model.active { try await Task.sleep(for: .milliseconds(30)) }
        try #require(!model.active)
    }

    @Test func changedApprovalRequiresFreshSelection() async throws {
        let model = Workspace(isolated: true)
        model.showExample()
        #expect(model.isSample)
        #expect(model.selected.isEmpty)
        for item in model.eligible { model.toggleSelection(item) }
        #expect(model.selectedBytes == 8_600_000_000)
        let decision = try draft(model)
        model.execute(decision, simulateChange: true)
        #expect(model.active)
        model.closeFolder()
        #expect(model.isSample)
        try await waitForJob(model)
        let result = try #require(model.result)
        #expect(result.rows.count == 2)
        #expect(result.moved == 0)
        #expect(model.delta?.changed == 1)
        #expect(model.selected.isEmpty)
        #expect(model.eligible.count == 1)
        #expect(model.page == .history)
        model.execute(decision)
        #expect(!model.active)
        let safe = try #require(model.eligible.first)
        model.toggleSelection(safe)
        let revised = try draft(model)
        #expect(revised.id != decision.id)
        model.execute(revised)
        try await waitForJob(model)
        #expect(model.result?.allocation == 6_200_000_000)
        #expect(model.result?.moved == 1)
        #expect(model.history.isEmpty)
        #expect(model.lastReceipt == nil)
        model.closeFolder()
        #expect(model.report == nil)
        #expect(model.result == nil)
        #expect(model.origin.isEmpty)
    }

    @Test func promotionToProtectedRemovesSelection() throws {
        let model = Workspace(isolated: true)
        model.showExample()
        let cache = try #require(model.eligible.first)
        model.toggleSelection(cache)
        let approval = try draft(model)
        model.toggleProtection(cache)
        #expect(model.protected.contains(cache.path))
        #expect(model.selection.isEmpty)
        model.toggleSelection(cache)
        #expect(model.selection.isEmpty)
        model.execute(approval)
        #expect(!model.active)
        model.panel = nil
        model.toggleProtection(cache)
        #expect(!model.protected.contains(cache.path))
        #expect(model.selection.isEmpty)
        #expect(model.savedCount == 0)
    }

    @Test func sampleStopNeverCreatesAReceiptOrChangesARealLocation() async throws {
        let model = Workspace(isolated: true)
        model.showExample()
        for item in model.candidates { model.toggleSelection(item) }
        #expect(model.selection.count == 2)
        model.execute(try draft(model))
        model.stop()
        try await waitForJob(model)
        #expect(model.selected.count == 2)
        #expect(model.result == nil)
        #expect(model.history.isEmpty)
        #expect(model.eligible.count == 2)
        model.compareFiles()
        #expect(!model.active)
        #expect(model.comparison == nil)
    }
}
