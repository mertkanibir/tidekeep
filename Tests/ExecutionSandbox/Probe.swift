// Run with python3 Scripts/ExecutionSmoke.py. The probe uses an injected mover.
import AppKit
import Foundation
import Security

private func log(_ message: String) {
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}

@MainActor
private final class Probe: NSObject, NSApplicationDelegate {
    private var started = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        log("Background app started")
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            log("ERROR timeout waiting for generated folder")
            exit(2)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !started, urls.count == 1, let url = urls.first else { exit(2) }
        started = true
        log("Received Open Document grant")
        Task {
            do {
                try await Self.run(url)
                let probe = url.path + "/Cargo.toml"
                let fd = open(probe, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY)
                if fd >= 0 {
                    close(fd)
                    log("The OS still permitted a raw open after release")
                    throw ProbeError.scope
                } else if errno == EPERM || errno == EACCES {
                    log("Confirmed raw-path access was denied after release")
                } else {
                    throw ProbeError.scope
                }
                log("PASS")
                exit(0)
            } catch {
                log("FAIL \((error as NSError).domain) \((error as NSError).code)")
                if let failure = error as? CleanupError { log(failure.localizedDescription) }
                if let failure = error as? ScanError { log(failure.localizedDescription) }
                exit(1)
            }
        }
    }

    private enum ProbeError: Error { case entitlement, location, scope, unexpected, skipped }

    private static func run(_ url: URL) async throws {
        let fm = FileManager.default
        guard let task = SecTaskCreateFromSelf(nil),
            SecTaskCopyValueForEntitlement(task, "com.apple.security.app-sandbox" as CFString, nil) as? Bool
                == true,
            let bundleID = Bundle.main.bundleIdentifier,
            NSHomeDirectory().hasSuffix("/Containers/" + bundleID + "/Data")
        else { throw ProbeError.entitlement }
        log("Sandbox entitlement and container verified")
        // Launch Services has already started this grant, just like an Open panel.
        // Balance only that start, exactly as the app does when the folder closes.
        defer { url.stopAccessingSecurityScopedResource() }
        guard url.isFileURL, let raw = realpath(url.path, nil) else { throw ProbeError.scope }
        defer { free(raw) }
        let path = String(cString: raw)
        guard let expected = Bundle.main.object(forInfoDictionaryKey: "GeneratedRoot") as? String,
            path.utf8.elementsEqual(expected.utf8),
            path.hasPrefix("/private/var/"), path.contains("/T/tidekeep-smoke-"),
            path.hasSuffix("/SyntheticWorkspace")
        else { throw ProbeError.location }
        let root = URL(filePath: path, directoryHint: .isDirectory)
        var entry = stat()
        guard lstat(path, &entry) == 0, entry.st_uid == geteuid(),
            (entry.st_mode & 0o777) == 0o700,
            try fm.contentsOfDirectory(atPath: path).isEmpty
        else { throw ProbeError.unexpected }
        log("Exactly the fresh empty folder was granted")

        let cache = root.appending(path: "target/debug/incremental")
        let crate = cache.appending(path: "tidekeepsmoke-0000000000000")
        let session = crate.appending(path: "s-0000000000-0000000-0000000000000000000000000")
        try fm.createDirectory(at: session, withIntermediateDirectories: true)
        for path in ["Cargo.toml", "target/CACHEDIR.TAG", "target/.rustc_info.json"] {
            try Data("Tidekeep synthetic marker".utf8).write(to: root.appending(path: path))
        }
        let old = Date(timeIntervalSinceNow: -21 * 86_400)
        for name in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
            let file = session.appending(path: name)
            try Data(repeating: 84, count: 8192).write(to: file)
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
        }
        for directory in [session, crate, cache] {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: directory.path)
        }
        log("Generated three project markers and three synthetic cache files")

        let report = try await Scanner.scan(root)
        guard report.complete, report.files == 6,
            report.candidates.count == 1, let item = report.candidates.first,
            item.eligible, item.path == "target/debug/incremental", item.files == 3
        else { throw ProbeError.unexpected }
        log("Rust scanner recognized the intended cache")
        let plan = try CleanupPlan(root: root, report: report, selected: [item], revision: 1)
        let journalURL = fm.temporaryDirectory.appending(path: UUID().uuidString)
        guard journalURL.path.contains(bundleID) else { throw ProbeError.location }
        let journal = try ExecutionJournal(directory: journalURL)
        defer { try? fm.removeItem(at: journalURL) }
        let executor = CleanupExecutor(journal: journal) { source, candidate in
            guard candidate == item, source.path == cache.path else { return .failed }
            log("Reached the injected mover for the exact generated cache")
            return .moved
        }
        let receipt = try await executor.execute(plan) {
            try await Scanner.scan(root)
        } currentRevision: {
            1
        }
        guard receipt.movedCount == 1, try journal.history() == [receipt],
            fm.fileExists(atPath: cache.path)
        else {
            log(receipt.items.first?.detail ?? "No item")
            throw ProbeError.skipped
        }
        log("Receipt verified and original cache left intact")
    }
}

@main
struct ExecutionSmoke {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Probe()
        app.setActivationPolicy(.prohibited)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
