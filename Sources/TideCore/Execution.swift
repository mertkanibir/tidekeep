import Foundation

/// Serializes explicit user approvals. A partial batch stops at the first
/// uncertain, failed or changed item. It never retries or rolls back a move.
public actor CleanupExecutor {
    typealias Mover = @Sendable (URL, Candidate) -> CleanupState

    private let journal: ExecutionJournal
    private let mover: Mover
    private var active = false

    public init() throws {
        journal = try ExecutionJournal.local()
        mover = ExecutionAccess.moveToTrash
    }

    /// Tests substitute only the final system call. All gates still run.
    init(journal: ExecutionJournal, mover: @escaping Mover) {
        self.journal = journal
        self.mover = mover
    }

    public func history() throws -> [CleanupReceipt] {
        try journal.history()
    }

    public func clearHistory() throws {
        guard !active else { throw CleanupError.busy }
        try journal.clear()
    }

    /// Keep the chosen location's security scope open for the whole call.
    /// rescan must perform a live read of that location on every invocation.
    public func execute(
        _ plan: CleanupPlan,
        rescan: @Sendable () async throws -> ScanReport,
        currentRevision: @Sendable () async -> UInt64
    ) async throws -> CleanupReceipt {
        guard !active else { throw CleanupError.busy }
        let lease = try journal.acquireWriter()
        active = true
        defer {
            active = false
            close(lease)
        }
        try plan.consume()
        var batch = Batch(plan: plan)
        try journal.store(batch.receipt, new: true)

        // Require the entire selection to pass before considering the first move.
        var start = 0
        do {
            try plan.checkLifetime(await currentRevision())
            let report = try await rescan()
            try plan.checkLifetime(await currentRevision())
            try batch.recheck(report, from: 0)
            for index in plan.selected.indices {
                try Task.checkCancellation()
                // A prior cache can take time to inspect. Reconfirm the
                // grant and pins before beginning another bytecode read.
                if plan.selected[index].kind == "pythonBytecode" {
                    try plan.checkLifetime(await currentRevision())
                }
                try ExecutionAccess.withLocalReads {
                    try batch.verify(index, at: .preflight)
                }
            }

            for index in plan.selected.indices {
                start = index
                let item = plan.selected[index]
                try plan.checkLifetime(await currentRevision())
                let live = try await rescan()
                try plan.checkLifetime(await currentRevision())
                try batch.recheck(live, from: index)

                batch.set(index, .uncertain, "The move is unconfirmed. Check Trash and the original folder.")
                try journal.store(batch.receipt, new: false)
                let revision = await currentRevision()
                try plan.checkLifetime(revision)
                let result = try ExecutionAccess.withLocalReads {
                    let source = try ExecutionAccess.checkDirectory(plan, item: item)
                    try batch.checkGate(index, source: source, report: live, revision: revision)
                    try batch.verify(index, at: .finalInventory)
                    try plan.checkLifetime(revision)

                    // No suspension points between the final native check and the move.
                    return mover(source, item)
                }
                switch result {
                case .moved:
                    batch.set(index, .moved, "Moved to Trash.")
                case .failed:
                    batch.set(index, .failed, "Could not move this cache to Trash.")
                case .skipped, .uncertain:
                    batch.set(index, .uncertain, CleanupError.interrupted.localizedDescription)
                }
                try journal.store(batch.receipt, new: false)
                if result != .moved { break }
            }
        } catch CleanupError.journal {
            // A prior durable intent remains uncertain if its outcome could not be saved.
            throw CleanupError.journal
        } catch {
            let reason: CleanupError
            if Task.isCancelled || error is CancellationError {
                reason = .cancelled
            } else {
                reason = error as? CleanupError ?? .unavailable
            }
            batch.stop(from: start, reason: reason)
            try journal.store(batch.receipt, new: false)
        }
        return batch.receipt
    }
}

private struct Batch {
    let plan: CleanupPlan
    var items: [CleanupOutcome]
    var changed = Set<Int>()
    private var unverifiedPython: Int?

    init(plan: CleanupPlan) {
        self.plan = plan
        items = plan.selected.enumerated().map { index, item in
            CleanupOutcome(
                id: index, kind: item.kind, bytes: item.bytes, state: .skipped,
                detail: "No move was attempted."
            )
        }
    }

    var receipt: CleanupReceipt {
        CleanupReceipt(id: plan.id, createdAt: plan.createdAt, items: items)
    }

    mutating func set(_ index: Int, _ state: CleanupState, _ detail: String) {
        let item = plan.selected[index]
        items[index] = CleanupOutcome(
            id: index, kind: item.kind, bytes: item.bytes, state: state, detail: detail
        )
    }

    mutating func recheck(_ report: ScanReport, from index: Int) throws {
        guard report.status == "ok", report.complete else { throw CleanupError.incomplete }
        guard plan.matches(report) else { throw CleanupError.invalidRoot }
        let grouped = Dictionary(grouping: report.candidates, by: \.path)
        for offset in index..<plan.selected.count {
            let item = plan.selected[offset]
            guard let found = grouped[item.path], found.count == 1,
                let observed = found.first, CleanupPlan.exact(observed, item)
            else {
                changed.insert(offset)
                continue
            }
        }
        guard changed.isEmpty else { throw CleanupError.changed }
    }

    enum Check { case preflight, finalInventory }

    mutating func verify(_ index: Int, at step: Check) throws {
        let item = plan.selected[index]
        do {
            switch step {
            case .preflight:
                _ = try ExecutionAccess.check(plan, item: item)
            case .finalInventory:
                try ExecutionAccess.checkInventory(plan, item: item)
            }
        } catch CleanupError.changed where item.kind == "pythonBytecode" {
            unverifiedPython = index
            throw CleanupError.changed
        }
    }

    mutating func stop(from index: Int, reason: CleanupError) {
        for offset in index..<items.count {
            let detail: String
            if let unverifiedPython {
                detail =
                    offset == unverifiedPython
                    ? "Unsupported or changed Python cache. Inspect this folder in Finder."
                    : "Another cache could not be verified. A new review is required."
            } else if changed.isEmpty {
                detail = reason.localizedDescription
            } else if changed.contains(offset) {
                detail = "This cache changed or disappeared. Scan again."
            } else {
                detail = "Another cache changed. A new review is required."
            }
            set(offset, .skipped, detail)
        }
    }

    /// Final pure cross-language decision, after a durable intent and native checks.
    func checkGate(_ index: Int, source: URL, report: ScanReport, revision: UInt64) throws {
        let item = plan.selected[index]
        guard let live = report.candidates.first(where: { $0.path == item.path })
        else { throw CleanupError.changed }
        let word = ReviewRequirement.evidence { fact in
            switch fact {
            case .root: plan.matches(report)
            case .containment:
                source.path.utf8.elementsEqual((plan.root.path + "/" + item.path).utf8)
                    && plan.rootDevice == live.device
            case .layout: CleanupPlan.supported(live, root: plan.root)
            case .complete: report.complete && report.status == "ok"
            case .unprotected: !CleanupPlan.protected(live, paths: plan.protectedPaths)
            case .quiet: CleanupPlan.quiet(live, now: Date())
            case .approved: plan.selected.contains(live)
            case .disjoint: Set(plan.selected.map(\.inode)).count == plan.selected.count
            case .current: plan.revision == revision && ContinuousClock.now < plan.deadline
            case .identity: live.device == item.device && live.inode == item.inode
            case .inventory: CleanupPlan.exact(item, live)
            case .intent: items[index].state == .uncertain && !Task.isCancelled
            }
        }
        guard ReviewGate.firstBlocker(word) == 0 else { throw CleanupError.changed }
    }
}
