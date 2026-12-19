#if DEBUG
import Foundation
import Testing
@testable import TideCore
@testable import Tidekeep

/// Exercises the same app model and Rust scanner used by the window.
/// Each test gets a fresh private directory and a simulated final move.
@Suite @MainActor
struct LiveFlowTests {
    struct Fixture {
        let parent: URL
        let workspace: URL
        let store: ProtectionStore
        let journal: ExecutionJournal

        init() throws {
            let fm = FileManager.default
            let real = try #require(realpath(fm.temporaryDirectory.path, nil))
            defer { free(real) }
            parent = URL(filePath: String(cString: real), directoryHint: .isDirectory)
                .appending(path: UUID().uuidString)
            workspace = parent.appending(path: "Projects")
            let old = Date(timeIntervalSinceNow: -20 * 86_400)
            for group in ["Archive", "Work"] {
                let root = workspace.appending(path: group + "/Orbit")
                let cache = root.appending(path: "target/debug/incremental")
                let crate = cache.appending(path: "orbit-0000000000000")
                let session = crate.appending(path: "s-0000000000-0000000-0000000000000000000000000")
                try fm.createDirectory(at: session, withIntermediateDirectories: true)
                for marker in ["Cargo.toml", "target/CACHEDIR.TAG", "target/.rustc_info.json"] {
                    try Data("Fixture".utf8).write(to: root.appending(path: marker))
                }
                for name in ["dep-graph.bin", "work-products.bin", "query-cache.bin"] {
                    let url = session.appending(path: name)
                    try Data(repeating: 8, count: 8192).write(to: url)
                    try fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
                }
                for url in [session, crate, cache] {
                    try fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
                }
            }
            store = try ProtectionStore(directory: parent.appending(path: "pins"))
            journal = try ExecutionJournal(directory: parent.appending(path: "receipts"))
        }

        func remove() { try? FileManager.default.removeItem(at: parent) }
    }

    func idle(_ workspace: Workspace) async throws {
        for _ in 0..<200 where workspace.active { try await Task.sleep(for: .milliseconds(25)) }
        try #require(!workspace.active)
    }

    private func ready(_ f: Fixture, mover: @escaping CleanupExecutor.Mover) async throws -> Workspace {
        let model = try Workspace(
            fixtureStore: f.store, executor: CleanupExecutor(journal: f.journal, mover: mover))
        model.accept(FolderGrant(fixture: f.workspace))
        try await idle(model)
        try #require(model.eligible.count == 2)
        for item in model.eligible { model.toggleSelection(item) }
        return model
    }

    @Test func cancellationKeepsOutcomePathsUntilDismissed() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let model = try await ready(f) { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return .moved
        }
        model.prepare()
        guard case .confirmation(let draft) = model.panel else { throw CleanupError.empty }
        model.execute(draft)
        try await idle(model)
        let result = try #require(model.result)
        #expect(result.rows.map(\.state) == [.moved, .skipped])
        #expect(result.rows.map(\.item.path) == draft.candidates.map(\.path))
        #expect(result.rows[0].item.path != result.rows[1].item.path)
        #expect(model.report == nil && model.origin.isEmpty && !model.canReview)
        let stored = try JSONEncoder().encode(model.history)
        #expect(!String(decoding: stored, as: UTF8.self).contains("Orbit"))
        model.dismissResult()
        #expect(model.result == nil && model.lastReceipt == nil)
    }

    @Test func concurrentPinStopsAlreadyPresentedApproval() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let model = try await ready(f) { _, _ in
            Issue.record("Stale pin generation reached a move")
            return .failed
        }
        model.prepare()
        guard case .confirmation(let draft) = model.panel else { throw CleanupError.empty }
        let item = try #require(draft.candidates.first)
        _ = try f.store.setProtected(true, root: f.workspace.path, candidate: item, expected: f.store.load())
        model.execute(draft)
        try await idle(model)
        #expect(model.history.isEmpty)
        #expect(model.protected.contains(item.path))
        #expect(model.selected.isEmpty)
        #expect(model.feedback?.warning == true)
    }

    @Test func failedSwitchForgetsTheOldFolderAndSelection() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let model = try await ready(f) { _, _ in .failed }
        model.accept(FolderGrant(fixture: f.parent.appending(path: "missing")))
        try await idle(model)
        #expect(model.selected.isEmpty)
        #expect(model.report == nil && model.previousReport == nil)
        #expect(model.origin.isEmpty)
        #expect(!model.canReview)
    }
}
#endif
