import AppKit
import Foundation
import Observation
import TideCore

enum Page: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case map = "Map"
    case large = "Files"
    case caches = "Caches"
    case planner = "Plan"
    case review = "Review"
    case pins = "Protected"
    case history = "Activity"
    static let tools: [Page] = [.overview, .map, .large, .caches, .planner]
    var id: Self { self }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .map: "chart.pie.fill"
        case .caches: "shippingbox"
        case .large: "doc.on.doc.fill"
        case .planner: "target"
        case .review: "tray.full.fill"
        case .pins: "pin.fill"
        case .history: "clock.arrow.circlepath"
        }
    }
}

enum Job: String {
    case scan = "Scanning folder"
    case recheck = "Checking your selection"
    case compare = "Comparing large files"
    case refresh = "Refreshing results"
}

struct VolumeInfo {
    var name: String
    var total: UInt64
    var available: UInt64
    var used: UInt64 { total > available ? total - available : 0 }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func local(_ location: URL = URL(fileURLWithPath: NSHomeDirectory())) -> Self {
        let values = try? location.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeNameKey,
        ])
        let total = UInt64(max(0, values?.volumeTotalCapacity ?? 0))
        return .init(
            name: values?.volumeName ?? "This Mac", total: total,
            available: min(total, UInt64(max(0, values?.volumeAvailableCapacity ?? 0))))
    }
    static let example = Self(name: "Sample disk", total: 512_000_000_000, available: 164_200_000_000)
}

enum Panel: Identifiable {
    case details(Candidate)
    case confirmation(Approval)
    case coverage, preferences, about, quickOpen, policy, guide
    enum Placement { case detail, workspace, approval }
    var placement: Placement {
        switch self {
        case .details, .coverage: .detail
        case .preferences, .quickOpen, .guide, .about, .policy: .workspace
        case .confirmation: .approval
        }
    }
    var inline: Bool { placement != .approval }
    var id: String {
        switch self {
        case .details(let c): "details-" + c.path
        case .confirmation(let draft): draft.id.uuidString
        case .coverage: "coverage"
        case .preferences: "preferences"
        case .about: "about"
        case .quickOpen: "quickOpen"
        case .policy: "policy"
        case .guide: "guide"
        }
    }
}

struct Approval: Identifiable {
    let id = UUID()
    let candidates: [Candidate]
    let revision: UInt64
    let plan: CleanupPlan?
    var bytes: UInt64 { candidates.reduce(0) { $0 + $1.bytes } }
}

/// Holding this object keeps the sandbox extension live. No bookmarks or path logs.
final class FolderGrant: Sendable {
    let url: URL
    private let stopOnRelease: Bool
    /// AppKit already started access from an open panel or a Dock file drop.
    /// Do not start it a second time. Bookmarks would need a different initializer.
    init(adopting url: URL) {
        self.url = url
        stopOnRelease = true
    }
    #if DEBUG
    init(fixture url: URL) {
        self.url = url
        stopOnRelease = false
    }
    #endif
    deinit { if stopOnRelease { url.stopAccessingSecurityScopedResource() } }
}

struct Feedback: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var warning = false
}

@MainActor @Observable final class Workspace {
    var page = Page.overview
    private(set) var navigationGeneration: UInt64 = 0
    var panel: Panel? {
        didSet {
            if case .preferences = oldValue, let panel {
                fromSettings = [Panel.guide, .about, .policy].contains { $0.id == panel.id }
            } else {
                fromSettings = false
            }
            if case .quickOpen = oldValue, case .details = panel {
                fromQuickOpen = true
            } else {
                fromQuickOpen = false
                if panel?.id != Panel.quickOpen.id {
                    quickQuery = ""
                    quickCursor = 0
                }
            }
            focus.quickMatch = nil
            focus.clearPreview()
        }
    }
    private(set) var fromSettings = false
    private(set) var fromQuickOpen = false
    // Quick Open owns its active text field. Rebuild its search index only
    // when opening a new search or returning from an inspection.
    @ObservationIgnored var quickQuery = ""
    @ObservationIgnored var quickCursor = 0
    func previewResult(_ destination: QuickOpenDestination?) {
        guard case .quickOpen = panel, let report else { return }
        switch destination {
        case .cache(let item):
            focus.quickMatch = .init(bytes: item.bytes, label: item.project, maximum: report.bytes)
        case .file(let file):
            focus.quickMatch = .init(
                bytes: file.bytes, label: ExplorerPath.name(file.path), maximum: report.bytes)
        default: focus.quickMatch = nil
        }
    }
    func dismissPanel() {
        panel = fromSettings ? .preferences : (fromQuickOpen ? .quickOpen : nil)
    }
    var feedback: Feedback?
    private var filters: [Page: String] = [:]
    func search(on tool: Page) -> String { filters[tool, default: ""] }
    func search(_ text: String, on tool: Page) { filters[tool] = text }
    var showingInspector: Bool { panel?.inline == true }
    var modal: Panel? {
        get { showingInspector ? nil : panel }
        set { if !showingInspector || newValue != nil { panel = newValue } }
    }
    var query: String {
        get { filters[page, default: ""] }
        set { filters[page] = newValue }
    }
    private(set) var fileGeneration: UInt64 = 0
    private(set) var mapDestination: Item?
    private(set) var mapGeneration: UInt64 = 0
    var focus = OceanFocus()
    var isExpanded: Bool { report != nil || page != .overview || showingInspector }
    var previousTool = Page.overview
    private(set) var report: ScanReport?
    private(set) var scannedAt: Date?
    private(set) var previousReport: ScanReport?
    private(set) var delta: ScanDelta?
    private(set) var volume: VolumeInfo
    private(set) var job: Job?
    private(set) var reviewStep = 0
    private(set) var scanSeconds: TimeInterval = 0
    private(set) var entries: UInt64 = 0
    private(set) var bytes: UInt64 = 0
    private(set) var isStopping = false
    private(set) var stale = false
    private var closeAfterJob = false
    private(set) var choosing = false
    private(set) var isSample = false
    private(set) var selected: Set<String> = []
    private(set) var protected: Set<String> = []
    private(set) var history: [CleanupReceipt] = []
    private(set) var result: ReviewResult?
    private(set) var lastReceipt: CleanupReceipt?
    private(set) var journalAvailable = false
    private(set) var pinStoreAvailable = true
    private(set) var comparison: ComparisonReport?
    private(set) var comparisonCount = 0
    private(set) var comparisonTotal = 0
    private var pinStore: ProtectionStore?
    private var pins: ProtectionSnapshot?
    @ObservationIgnored private var pinIndex = ProtectionIndex()
    private(set) var pinCoverage = ProtectionCoverage()
    private var sampleRemoved: Set<String> = []
    private var sampleChanged = false
    private var sampleTime = Date()
    private var grant: FolderGrant?
    private var revision: UInt64 = 0
    private var runID = UUID()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var executor: CleanupExecutor?
    @ObservationIgnored private let isolated: Bool

    init(isolated: Bool = false) {
        self.isolated = isolated
        volume = isolated ? .example : .local()
        guard !isolated else { return }
        do {
            let store = try ProtectionStore()
            pinStore = store
            pins = try store.load()
        } catch { pinStoreAvailable = false }
        executor = try? CleanupExecutor()
        journalAvailable = executor != nil
    }

    #if DEBUG
    init(fixtureStore: ProtectionStore, executor: CleanupExecutor) throws {
        self.isolated = false
        volume = .example
        pinStore = fixtureStore
        pins = try fixtureStore.load()
        self.executor = executor
        journalAvailable = true
    }
    #endif

    var moveLimit: Int {
        if isSample { return 16 }
        // Each directory requires a new full scan and a final subtree check.
        // Reserve headroom for the sheet, preflight, disk variability and journal.
        return max(1, min(16, Int(120 / max(1, scanSeconds)) - 1))
    }
    var operationTitle: String {
        if isStopping { return "Stopping…" }
        if job == .recheck && reviewStep > 0 {
            return "Checking and moving \(reviewStep) of \(selected.count)"
        }
        return job?.rawValue ?? ""
    }
    var stopTitle: String {
        job == .refresh ? "Stop refresh" : job == .recheck && !isSample ? "Stop remaining moves" : "Stop"
    }
    var active: Bool { job != nil }
    var canReview: Bool {
        guard let report, report.complete, !stale, !active, !choosing else { return false }
        return isSample || (!isolated && journalAvailable && pinStoreAvailable && grant != nil)
    }
    var folderName: String {
        if isSample { return "Sample Projects" }
        return grant?.url.lastPathComponent ?? "No folder selected"
    }
    var candidates: [Candidate] { report?.candidates ?? [] }
    var eligible: [Candidate] {
        guard canReview else { return [] }
        return candidates.filter { $0.eligible && !protected.contains($0.path) }
    }
    var selection: [Candidate] { candidates.filter { selected.contains($0.path) } }
    var selectedBytes: UInt64 { selection.reduce(0) { $0 + $1.bytes } }
    var savedCount: Int { pins?.count ?? 0 }
    var origin: String { isSample ? "Sample Projects" : grant?.url.path ?? "" }

    func navigate(_ target: Page) {
        guard !active, !choosing else { return }
        if showingInspector { panel = nil }
        focus.clearPreview()
        if page != target, Page.tools.contains(page) { previousTool = page }
        navigationGeneration &+= 1
        page = target
    }

    func openResult(_ file: Item) {
        guard !active, !choosing, report?.largeFiles.contains(file) == true else { return }
        fileGeneration &+= 1
        navigate(.large)
        query = file.path
    }

    func explore(_ item: Item) {
        guard !active, !choosing, !stale, item.directory, report?.items.contains(item) == true else { return }
        mapDestination = item
        mapGeneration &+= 1
        navigate(.map)
    }

    private func clearExploration() {
        filters = [:]
        mapDestination = nil
        focus = OceanFocus()
        previousTool = .overview
    }

    enum Shortcut { case folder, downloads, xcode }

    @discardableResult
    func choose(_ shortcut: Shortcut = .folder, startingAt: URL? = nil) -> Bool {
        guard !isolated, !active, panel == nil, !choosing else { return false }
        NSApp.activate(ignoringOtherApps: true)
        guard
            let window = NSApp.mainWindow ?? NSApp.keyWindow
                ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain })
        else {
            feedback = Feedback(
                title: "Open the main window", message: "Choose a folder from the Tidekeep window.",
                warning: true)
            return false
        }
        let destination: Page
        switch shortcut {
        case .downloads: destination = .large
        case .xcode: destination = .caches
        case .folder:
            destination = [.map, .caches, .planner, .large, .pins].contains(page) ? page : .overview
        }
        window.makeKeyAndOrderFront(nil)
        choosing = true
        let dialog = NSOpenPanel()
        dialog.title = "Select a local folder"
        dialog.message =
            "Tidekeep scans file metadata. The selected folder also permits changes for separately approved Trash moves."
        dialog.prompt = "Scan folder"
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.canCreateDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.resolvesAliases = false
        if shortcut != .folder {
            let home = URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? NSHomeDirectory())
            let path = shortcut == .downloads ? "Downloads" : "Library/Developer/Xcode/DerivedData"
            dialog.directoryURL = home.appendingPathComponent(path, isDirectory: true)
        }
        if let startingAt { dialog.directoryURL = startingAt }
        // A sheet returns to the main run loop while the system picker owns input.
        // The URL returned by the sheet is the sole grant, never the drag payload.
        dialog.beginSheetModal(for: window) { [weak self] response in
            self?.choosing = false
            if response == .abort {
                self?.feedback = Feedback(
                    title: "Folder picker unavailable",
                    message: "Try again or drag a local folder onto Tidekeep’s Dock icon.", warning: true)
            }
            guard response == .OK, let url = dialog.url else { return }
            let incoming = FolderGrant(adopting: url)
            self?.accept(incoming, landing: destination)
        }
        return true
    }

    func accept(_ incoming: FolderGrant, landing: Page = .overview) {
        let url = incoming.url
        guard !isolated, !active, !choosing, panel == nil, url.isFileURL,
            url.host == nil || url.host == "" || url.host == "localhost"
        else { return }
        closeFolder()
        scan(incoming, keeping: false, landing: landing)
    }

    func rescan() {
        guard !active, !choosing, panel == nil else { return }
        if isSample {
            showExample()
        } else if let grant {
            scan(grant, keeping: true)
        } else {
            choose()
        }
    }

    private func scan(_ location: FolderGrant, keeping: Bool, landing: Page = .overview) {
        let id = begin(.scan)
        let start = ProcessInfo.processInfo.systemUptime
        let previous = keeping ? report : nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { finish(id) }
            do {
                let update = try await Scanner.scan(location.url) { [weak self] sample in
                    Task { @MainActor in
                        guard let self, self.runID == id, self.job == .scan else { return }
                        self.entries = sample.entries
                        self.bytes = sample.bytes
                    }
                }
                try Task.checkCancellation()
                guard update.root.utf8.elementsEqual(location.url.path.utf8) else {
                    throw ScanError.malformed
                }
                if !keeping { page = landing }
                scanSeconds = max(0, ProcessInfo.processInfo.systemUptime - start)
                grant = location
                isSample = false
                install(update, previous: previous)
                volume = .local(location.url)
                refreshProtected()
            } catch is CancellationError {
                if keeping { invalidateReview() }
                feedback = Feedback(title: "Scan stopped", message: "No files were changed.")
            } catch {
                if keeping {
                    invalidateReview()
                    stale = true
                    comparison = nil
                    previousReport = nil
                }
                feedback = Feedback(
                    title: "Couldn’t scan this folder", message: error.localizedDescription, warning: true)
            }
        }
    }

    func showExample() {
        guard !active, !choosing, panel == nil else { return }
        grant = nil
        isSample = true
        sampleRemoved = []
        sampleChanged = false
        scanSeconds = 0
        sampleTime = Date()
        volume = .example
        protected = ["Work/Orbit/target/debug/incremental"]
        install(Sample.report(now: sampleTime))
        page = .overview
    }

    private func install(_ incoming: ScanReport, previous: ScanReport? = nil) {
        revision &+= 1
        comparison = nil
        pinIndex = ProtectionIndex()
        pinCoverage = ProtectionCoverage()
        stale = false
        report = incoming
        scannedAt = Date()
        selected.removeAll()
        result = nil
        lastReceipt = nil
        clearExploration()
        previousReport = previous
        delta = previous.map { ScanDelta(earlier: $0, later: incoming) }
        feedback = nil
    }

    func windowClosed() {
        if active {
            closeAfterJob = true
            stop()
        } else {
            panel = nil
            closeFolder()
        }
    }

    func closeFolder() {
        guard !active, !choosing, panel == nil else { return }
        revision &+= 1
        grant = nil
        pinIndex = ProtectionIndex()
        pinCoverage = ProtectionCoverage()
        isSample = false
        volume = isolated ? .example : .local()
        comparison = nil
        report = nil
        stale = false
        scannedAt = nil
        selected = []
        protected = []
        delta = nil
        previousReport = nil
        result = nil
        lastReceipt = nil
        feedback = nil
        clearExploration()
        navigate(.overview)
    }

    func reloadProtections() {
        guard !isolated, !active, !isSample else { return }
        refreshProtected()
    }

    private func refreshProtected() {
        guard !isSample, !isolated else { return }
        do {
            if pinStore == nil { pinStore = try ProtectionStore() }
            guard let pinStore else { throw ProtectionError.unavailable }
            let updated = try pinStore.load()
            if let pins, pins != updated { invalidateReview() }
            pins = updated
            if let report {
                pinCoverage = try pinIndex.coverage(in: report, pins: updated)
                protected = pinCoverage.protectedPaths
                selected.subtract(protected)
            }
            pinStoreAvailable = true
        } catch {
            pinStoreAvailable = false
            invalidateReview()
        }
    }

    private func invalidateReview() {
        selected.removeAll()
        revision &+= 1
        if case .confirmation = panel {
            panel = nil
            feedback = Feedback(
                title: "Review cleared",
                message: "Protections changed or could not be verified. Review the updated folder again.",
                warning: true)
        }
    }

    func toggleProtection(_ item: Candidate) {
        guard !active, let report, candidates.contains(item), !pinCoverage.inheritedPaths.contains(item.path)
        else { return }
        let removing = protected.contains(item.path)
        if isSample {
            if removing { protected.remove(item.path) } else { protected.insert(item.path) }
        } else {
            guard pinStoreAvailable, let pinStore, let expected = pins else { return }
            do {
                pins = try pinStore.setProtected(
                    !removing, root: report.root, candidate: item, expected: expected)
            } catch {
                invalidateReview()
                feedback = Feedback(
                    title: "Couldn’t change this pin", message: error.localizedDescription, warning: true)
            }
            refreshProtected()
        }
        selected.remove(item.path)
        revision &+= 1
    }

    func toggleSelection(_ item: Candidate) {
        guard canReview, eligible.contains(item) else { return }
        if selected.contains(item.path) {
            selected.remove(item.path)
        } else if selected.count >= moveLimit {
            feedback = Feedback(
                title: "Review in smaller groups",
                message: "Based on the last scan, review up to " + String(moveLimit)
                    + " folders at a time to leave room for rechecks.", warning: true)
            return
        } else {
            selected.insert(item.path)
        }
        revision &+= 1
    }

    func prepare() {
        let current = revision
        reloadProtections()
        guard current == revision else {
            feedback = Feedback(
                title: "Review cleared", message: "Protection state changed. Check your selection again.",
                warning: true)
            return
        }
        guard canReview, !selection.isEmpty, selection.count <= moveLimit else { return }
        do {
            let plan: CleanupPlan?
            if isSample {
                plan = nil
            } else {
                guard let grant, let report, !isolated else { throw CleanupError.invalidRoot }
                plan = try CleanupPlan(
                    root: grant.url, report: report, selected: selection, revision: revision,
                    protectedPaths: protected)
            }
            panel = .confirmation(Approval(candidates: selection, revision: revision, plan: plan))
        } catch {
            feedback = Feedback(title: "Review unavailable", message: error.localizedDescription, warning: true)
        }
    }

    func execute(_ draft: Approval, simulateChange: Bool = false) {
        guard case .confirmation(let activeDraft) = panel, activeDraft.id == draft.id,
            draft.revision == revision, canReview, selection == draft.candidates
        else { return }
        panel = nil
        if isSample {
            guard draft.plan == nil else { return }
            runExample(draft, changed: simulateChange)
            return
        }
        guard !isolated, let plan = draft.plan, let executor, let location = grant,
            let pinStore, let expected = pins
        else { return }
        let id = begin(.recheck)
        reviewStep = -1
        task = Task { [weak self] in
            guard let self else { return }
            defer { finish(id) }
            var outcome: CleanupReceipt?
            var errorMessage: String?
            do {
                let lease = try pinStore.acquireReview(expected: expected)
                defer { withExtendedLifetime(lease) {} }
                outcome = try await executor.execute(
                    plan,
                    rescan: { [weak self] in
                        await self?.startReviewStep(id)
                        return try await Scanner.scan(location.url)
                    },
                    currentRevision: { [weak self] in
                        do { try lease.check() } catch { return .max }
                        return await self?.revision ?? .max
                    })
            } catch { errorMessage = error.localizedDescription }
            // Always discard the old plan. A fresh read is needed even after a partial attempt.
            revision &+= 1
            selected = []
            job = .refresh
            let before = report
            let after = try? await Scanner.scan(location.url)
            if let after {
                install(after, previous: before)
                refreshProtected()
            } else {
                comparison = nil
                report = nil
                clearExploration()
                scannedAt = nil
                delta = nil
                previousReport = nil
                grant = nil
                pinIndex = ProtectionIndex()
                pinCoverage = ProtectionCoverage()
                protected = []
            }
            volume = .local(location.url)
            page = .history
            await refreshHistory()
            let saved = history.first { $0.id == plan.id }
            lastReceipt = outcome ?? saved
            result = ReviewResult(
                root: location.url.path, selection: draft.candidates, after: after,
                receipt: lastReceipt, simulated: false)
            if let errorMessage {
                feedback = Feedback(title: "Review stopped", message: errorMessage, warning: true)
            } else if after == nil {
                feedback = Feedback(
                    title: "Folder view closed",
                    message:
                        "The follow-up scan didn’t finish. Check the outcomes below, then choose the folder again.",
                    warning: true)
            }
        }
    }

    private func startReviewStep(_ id: UUID) {
        guard runID == id, job == .recheck else { return }
        reviewStep += 1
    }

    private func runExample(_ draft: Approval, changed: Bool) {
        let previous = report
        let id = begin(.recheck)
        task = Task {
            defer { finish(id) }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            if changed {
                sampleChanged = true
            } else {
                sampleRemoved.formUnion(draft.candidates.map(\.path))
            }
            install(
                Sample.report(now: sampleTime, changed: sampleChanged, removed: sampleRemoved),
                previous: previous)
            result = ReviewResult(
                root: origin, selection: draft.candidates, after: report, receipt: nil,
                simulated: true, simulateChange: changed)
            page = .history
        }
    }

    /// Browsing a nested map is read only. It cannot replace the checkout
    /// inventory, transfer approvals, or outlive the grant it borrowed.
    func inspectSubfolder(_ relative: String, breadcrumbs: [Item]) async throws -> ScanReport {
        guard !active, !choosing, !isSample, !isolated, !stale, let location = grant, let report else {
            throw ScanError.invalidLocation
        }
        let session = scannedAt
        defer { withExtendedLifetime(location) {} }
        let detail = try await MapInspection.scan(
            root: location.url, report: report,
            relative: relative, breadcrumbs: breadcrumbs)
        guard !active, !stale, grant === location, session == scannedAt else { throw CancellationError() }
        return detail
    }

    func compareFiles() {
        guard !active, !choosing, !isSample, !isolated, !stale, let report, let location = grant else { return }
        comparison = nil
        comparisonCount = 0
        comparisonTotal = 0
        let id = begin(.compare)
        task = Task { [self] in
            defer { withExtendedLifetime(location) { finish(id) } }
            do {
                let results = try await ContentComparison.compare(report) { [weak self] completed, total in
                    Task { @MainActor in
                        guard let self, self.runID == id, self.job == .compare else { return }
                        self.comparisonCount = completed
                        self.comparisonTotal = total
                    }
                }
                try Task.checkCancellation()
                comparison = results
            } catch is CancellationError {
                feedback = Feedback(title: "Comparison stopped", message: "No files were changed.")
            } catch {
                feedback = Feedback(
                    title: "Comparison unavailable", message: error.localizedDescription, warning: true)
            }
        }
    }

    func reveal(_ relative: String) {
        guard !active, !isSample, let grant,
            relative.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
                !$0.isEmpty && $0 != ".." && $0 != "."
            })
        else { return }
        let url = grant.url.appendingPathComponent(relative)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func dismissResult() {
        result = nil
        lastReceipt = nil
    }

    func refreshHistory() async {
        guard let executor else { return }
        do {
            history = try await executor.history()
            journalAvailable = true
        } catch { journalAvailable = false }
    }

    func clearHistory() async {
        guard !active, let executor else { return }
        do {
            try await executor.clearHistory()
            result = nil
            lastReceipt = nil
            await refreshHistory()
        } catch {
            feedback = Feedback(
                title: "Couldn’t clear activity", message: error.localizedDescription, warning: true)
        }
    }

    private func begin(_ label: Job) -> UUID {
        job = label
        reviewStep = 0
        feedback = nil
        isStopping = false
        runID = UUID()
        entries = 0
        bytes = 0
        return runID
    }

    private func finish(_ id: UUID) {
        if runID == id {
            task = nil
            job = nil
            isStopping = false
            if closeAfterJob {
                closeAfterJob = false
                closeFolder()
            }
        }
    }

    func stop() {
        guard active else { return }
        isStopping = true
        task?.cancel()
    }
}

/// Keep the footer useful for a folder of ordinary documents too. Only the
/// Review page can open approval and no footer action can execute a move.
extension Workspace {
    enum FooterAction: Equatable {
        case visit(Page, String)
        case chooseFolder, rescan, coverage
        case approve(sample: Bool)
        var title: String {
            switch self {
            case .visit(_, let label): label
            case .chooseFolder: "Choose another folder"
            case .rescan: "Rescan"
            case .coverage: "Scan coverage"
            case .approve(let sample): sample ? "Review sample" : "Review moves"
            }
        }
    }
    var selectionSummary: String {
        if stale { return "Results need updating" }
        guard let report, report.complete else { return "Partial scan" }
        if report.candidates.isEmpty {
            if report.files == 0 { return report.skipped == 0 ? "No files found" : "No files measured" }
            return "\(Format.size(report.bytes)) measured"
        }
        let ready = eligible
        return ready.isEmpty ? "No eligible caches" : "\(Format.size(ready.reduce(0){$0+$1.bytes})) reviewable"
    }
    var footerAction: FooterAction {
        if stale { return .rescan }
        guard let report else { return .chooseFolder }
        if !report.complete { return .coverage }
        if !selected.isEmpty {
            return page == .review ? .approve(sample: isSample) : .visit(.review, "Review")
        }
        if report.candidates.isEmpty {
            if report.files == 0 { return report.skipped == 0 ? .chooseFolder : .coverage }
            if page != .large && !report.largeFiles.isEmpty { return .visit(.large, "Browse files") }
            return page == .map ? .visit(.overview, "Overview") : .visit(.map, "View map")
        }
        if page == .caches {
            return eligible.isEmpty ? .visit(.large, "See files") : .visit(.planner, "Set a target")
        }
        return .visit(.caches, eligible.isEmpty ? "Inspect caches" : "Choose caches")
    }
    func runFooterAction(_ action: FooterAction) {
        guard report != nil, !active, !choosing, panel == nil, action == footerAction else { return }
        switch action {
        case .visit(let target, _): navigate(target)
        case .chooseFolder: choose()
        case .rescan: rescan()
        case .coverage: panel = .coverage
        case .approve: prepare()
        }
    }
}
