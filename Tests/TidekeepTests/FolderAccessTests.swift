#if DEBUG
import Foundation
import Testing
@testable import TideCore
@testable import Tidekeep

/// Observe the lifetime of the actual object that owns the folder grant.
/// Fixture URLs have no sandbox extension, so these tests never revoke access.
@Suite @MainActor
struct FolderAccessTests {
    private let flow = LiveFlowTests()

    private struct Lifetime {
        weak var grant: FolderGrant?
        var held: Bool { grant != nil }
    }

    private func offer(_ url: URL, to model: Workspace) -> Lifetime {
        let grant = FolderGrant(fixture: url)
        model.accept(grant)
        return Lifetime(grant: grant)
    }

    private func workspace(_ fixture: LiveFlowTests.Fixture) throws -> Workspace {
        let executor = CleanupExecutor(journal: fixture.journal) { _, _ in
            Issue.record("Changing folder access must never move a file")
            return .failed
        }
        return try Workspace(fixtureStore: fixture.store, executor: executor)
    }

    @Test func documentFoldersOfferUsefulReadOnlyDestinations() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let folder = fixture.workspace.appending(path: "Documents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = offer(folder, to: model)
        try await flow.idle(model)
        #expect(model.footerAction == .chooseFolder)
        try Data(repeating: 77, count: 8192).write(to: folder.appending(path: "sample.dat"))
        model.rescan()
        try await flow.idle(model)
        #expect(model.footerAction == .visit(.large, "Browse files"))
        model.runFooterAction(model.footerAction)
        #expect(model.page == .large && model.footerAction == .visit(.map, "View map"))
        model.runFooterAction(model.footerAction)
        #expect(model.page == .map && model.selected.isEmpty && model.modal == nil)
        model.closeFolder()
    }

    @Test func grantSurvivesScanRescanAndComparisonUntilClose() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let current = offer(fixture.workspace, to: model)
        #expect(model.job == .scan)
        #expect(current.held)
        try await flow.idle(model)
        #expect(model.origin == fixture.workspace.path)
        #expect(current.held)

        model.rescan()
        #expect(model.job == .scan)
        model.closeFolder()
        #expect(current.held)
        try await flow.idle(model)
        #expect(model.previousReport != nil)
        model.rescan()
        model.stop()
        try await flow.idle(model)
        #expect(current.held)
        #expect(model.report != nil)

        model.compareFiles()
        #expect(model.job == .compare)
        model.showExample()
        #expect(!model.isSample)
        #expect(current.held)
        try await flow.idle(model)
        #expect(model.comparison != nil)
        #expect(current.held)
        model.closeFolder()
        #expect(!current.held)
        #expect(model.report == nil && model.previousReport == nil && model.comparison == nil)
    }

    @Test func switchingFoldersThenOpeningSampleReleasesEachGrant() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let original = offer(fixture.workspace, to: model)
        try await flow.idle(model)
        try #require(original.held)
        let next = fixture.parent.appending(path: "Empty folder")
        try FileManager.default.createDirectory(at: next, withIntermediateDirectories: false)
        let replacement = offer(next, to: model)
        #expect(!original.held)
        #expect(replacement.held)
        try await flow.idle(model)
        #expect(model.origin == next.path)
        #expect(model.report?.files == 0)
        #expect(replacement.held)
        model.showExample()
        #expect(model.isSample)
        #expect(!replacement.held)
    }

    @Test func rejectedHandoffsNeverReplaceAnExistingGrant() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let current = offer(fixture.workspace, to: model)
        let next = fixture.workspace.appending(path: "Archive")
        #expect(!offer(next, to: model).held)
        try await flow.idle(model)
        try #require(current.held)
        model.panel = .preferences
        #expect(!offer(next, to: model).held)
        model.panel = nil
        var remote = try #require(URLComponents(url: next, resolvingAgainstBaseURL: false))
        remote.host = "remote.invalid"
        let remoteURL = try #require(remote.url)
        #expect(!offer(remoteURL, to: model).held)
        #expect(!model.active)
        #expect(current.held)
        #expect(model.origin == fixture.workspace.path)
    }

    @Test func cancelledAndFailedFirstScansReleasePendingGrants() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let pending = offer(fixture.workspace, to: model)
        // Cancel before yielding the main actor to the scan task.
        model.stop()
        #expect(pending.held)
        try await flow.idle(model)
        #expect(!pending.held)
        #expect(model.feedback?.warning == false)
        #expect(model.report == nil && model.origin.isEmpty)
        let failed = offer(fixture.parent.appending(path: "missing"), to: model)
        #expect(failed.held)
        try await flow.idle(model)
        #expect(!failed.held)
        #expect(model.feedback?.warning == true)
        #expect(model.report == nil && model.origin.isEmpty)
    }

    @Test func dismissedApprovalCannotKeepOrReuseAClosedGrant() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let current = offer(fixture.workspace, to: model)
        try await flow.idle(model)
        let item = try #require(model.eligible.first)
        model.toggleSelection(item)
        model.prepare()
        guard case .confirmation(let draft) = model.panel else { throw CleanupError.empty }
        model.closeFolder()
        #expect(current.held)
        model.panel = nil
        model.closeFolder()
        #expect(!current.held)
        model.execute(draft)
        #expect(!model.active && model.selected.isEmpty)
        #expect(try fixture.journal.history().isEmpty)
    }

    @Test func failedRescanBlocksStaleActions() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let current = offer(fixture.workspace, to: model)
        try await flow.idle(model)
        let item = try #require(model.eligible.first)
        model.toggleSelection(item)
        try FileManager.default.moveItem(at: fixture.workspace, to: fixture.parent.appending(path: "moved"))
        model.rescan()
        try await flow.idle(model)
        #expect(model.stale && !model.canReview && model.selected.isEmpty)
        model.prepare()
        model.compareFiles()
        #expect(!model.active && model.panel == nil && model.comparison == nil)
        model.windowClosed()
        #expect(!current.held && model.report == nil && !model.stale)
    }

    @Test func closingDuringScanReleasesWhenItEnds() async throws {
        let fixture = try LiveFlowTests.Fixture()
        defer { fixture.remove() }
        let model = try workspace(fixture)
        let current = offer(fixture.workspace, to: model)
        model.windowClosed()
        try await flow.idle(model)
        #expect(!current.held && model.report == nil)
        #expect(model.selected.isEmpty && model.origin.isEmpty)
    }
}
#endif
