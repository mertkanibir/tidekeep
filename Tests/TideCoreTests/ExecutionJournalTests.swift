import Foundation
import Testing
@testable import TideCore

struct ExecutionJournalTests {
    private let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appending(path: UUID().uuidString)

    private func receipt(_ state: CleanupState, id: UUID = UUID()) -> CleanupReceipt {
        CleanupReceipt(
            id: id, createdAt: Date(),
            items: [
                CleanupOutcome(id: 0, kind: "cargo", bytes: 50, state: state, detail: "Example"),
                CleanupOutcome(id: 1, kind: "xcode", bytes: 12, state: .skipped, detail: "Skipped"),
            ]
        )
    }

    @Test func durableIntentSurvivesReopeningWithoutReplaying() throws {
        let journal = try ExecutionJournal(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pending = receipt(.uncertain)
        try journal.store(pending, new: true)
        #expect(throws: CleanupError.used) { try journal.store(pending, new: true) }

        let reopened = try ExecutionJournal(directory: directory)
        #expect(try reopened.history() == [pending])
        let finished = receipt(.moved, id: pending.id)
        try reopened.store(finished, new: false)
        let recovered = try journal.history()
        #expect(recovered == [finished])
        #expect(recovered.first?.movedCount == 1)
        #expect(recovered.first?.movedBytes == 50)
        #expect(recovered.first?.needsReview == true)

        try journal.clear()
        #expect(try reopened.history().isEmpty)
        #expect(throws: CleanupError.journal) { try journal.store(finished, new: false) }
    }

    @Test func rejectsSharedOrRedirectedJournalDirectories() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }
        let shared = directory.appending(path: "shared")
        try manager.createDirectory(at: shared, withIntermediateDirectories: true)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shared.path)
        #expect(throws: CleanupError.journal) { try ExecutionJournal(directory: shared) }
        let redirect = directory.appending(path: "redirect")
        try manager.createSymbolicLink(at: redirect, withDestinationURL: shared)
        #expect(throws: CleanupError.journal) { try ExecutionJournal(directory: redirect) }
    }
}
