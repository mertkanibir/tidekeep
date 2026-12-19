import Darwin
import Foundation
import Synchronization

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Failure(message) }
}

private func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

private func milliseconds(_ ticks: UInt64) -> Double { Double(ticks) / 1_000_000 }

private func display(_ value: Double) -> String {
    String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
}

private func peakMiB() throws -> Double {
    var usage = rusage()
    try require(getrusage(RUSAGE_SELF, &usage) == 0, "Could not read process memory.")
    return Double(usage.ru_maxrss) / 1_048_576
}

// No input paths. The launcher creates, owns and later removes the private working directory.
private enum Fixture {
    // Width is set by the launcher. Never consume an external directory.
    static let stress = CommandLine.arguments.dropFirst().elementsEqual(["--million"])
    static let width = stress ? 1000 : 100
    static let files = UInt64(width) * 1000
    static let regular = [
        ("Sources", "swift"), ("Tests", "swift"), ("Resources", "json"), ("Documentation", "md"),
        ("Scripts", "py"), ("web", "ts"), ("Native", "rs"), ("Support", "h"), ("node_modules", "js"),
    ]
    static let caches = [(".build", "o"), (".gradle", "bin"), (".venv", "py"), ("Index.noindex", "record")]
    static let payload = [UInt8](repeating: 27, count: 1024)

    // Foundation can shorten the physical temporary path to a symlink alias.
    // The scanner deliberately disallows symlinks in every path component.
    private static func physical(_ path: String) throws -> URL {
        guard let pointer = realpath(path, nil) else { throw Failure("Could not resolve temporary storage.") }
        defer { free(pointer) }
        return URL(fileURLWithPath: String(cString: pointer), isDirectory: true)
    }

    static func create() throws -> URL {
        let work = try physical(".")
        let temporary = try physical(FileManager.default.temporaryDirectory.path)
        try require(
            (CommandLine.arguments.count == 1 || stress)
                && work.lastPathComponent.hasPrefix("tidekeep-benchmark.")
                && work.deletingLastPathComponent().path == temporary.path,
            "Run Scripts/benchmark.sh or Scripts/benchmark.sh --million."
        )
        let root = work.appendingPathComponent("Generated-\(UUID().uuidString)", isDirectory: true)
        try directory(root.path)
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
        try require(fd >= 0 && close(fd) == 0, "Could not open the generated root without following links.")
        for project in 0..<100 {
            let path = root.path + "/project-\(project)"
            try directory(path)
            try directory(path + "/.git")
            try require(symlink("Sources", path + "/source-link") == 0, "Could not create fixture link.")
            for (name, suffix) in regular + [caches[project % caches.count]] {
                let folder = path + "/" + name
                try directory(folder)
                for i in 0..<width {
                    let file = name == ".build" && i == 0 ? "workspace-state.json" : "module_\(i).\(suffix)"
                    try createFile(folder + "/" + file, written: i.isMultiple(of: 10))
                }
            }
        }
        return root
    }

    private static func directory(_ path: String) throws {
        try require(mkdir(path, 0o700) == 0, "Could not create a new fixture directory.")
    }

    private static func createFile(_ path: String, written: Bool) throws {
        let fd = open(path, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY | O_CLOEXEC, 0o600)
        try require(fd >= 0, "Could not create a new fixture file.")
        let success: Bool
        if written {
            success = payload.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) == $0.count }
        } else {
            success = ftruncate(fd, 4096) == 0
        }
        try require(close(fd) == 0 && success, "Could not finish a fixture file.")
    }

    static func validate(_ report: ScanReport) throws {
        try require(report.complete && report.skipped == 200, "Unexpected coverage or excluded entry count.")
        try require(report.files == files && report.folders == 1_100, "File or directory totals changed.")
        try require(report.logical == UInt64(width) * 3_788_800 && report.bytes > 0, "Invalid storage totals.")
        try require(
            report.items.count == 100
                && report.items.allSatisfy { $0.files == UInt64(width * 10) && $0.children.count == 10 }
                && report.largeFiles.count == 100, "Unexpected report projection."
        )
        let kinds = Dictionary(grouping: report.candidates, by: \.kind).mapValues(\.count)
        try require(
            kinds == ["node": 100, "swift": 25, "gradle": 25, "xcode": 25, "python": 25]
                && report.candidates.allSatisfy { !$0.eligible && $0.files == UInt64(width) },
            "Unexpected developer cache results."
        )
    }
}

private struct Measurement {
    let total: Double
    let firstCallback: Double
    let firstPositive: Double?
    let callbacks: Int
    let allocated: UInt64
}

private final class Trace: Sendable {
    struct Event {
        let time: UInt64
        let progress: ScanProgress
    }

    let events = Mutex<[Event]>([])

    func receive(_ value: ScanProgress) {
        let event = Event(time: now(), progress: value)
        events.withLock { $0.append(event) }
    }
}

private func measure(_ root: URL) async throws -> Measurement {
    let trace = Trace()
    let start = now()
    let report = try await Scanner.scan(root) { trace.receive($0) }
    let end = now()
    try Fixture.validate(report)
    let events = trace.events.withLock { $0 }
    guard let first = events.first, first.progress.entries == 0, first.progress.bytes == 0 else {
        throw Failure("Missing initial progress.")
    }
    var previous = first.progress
    for event in events {
        let value = event.progress
        try require(
            previous.entries <= value.entries && value.entries <= Fixture.files + 1300
                && previous.bytes <= value.bytes && value.bytes <= report.bytes,
            "Progress was out of order or beyond the final totals."
        )
        previous = value
    }
    let firstPositive = events.first { $0.progress.entries > 0 }
    return Measurement(
        total: milliseconds(end - start), firstCallback: milliseconds(first.time - start),
        firstPositive: firstPositive.map { milliseconds($0.time - start) },
        callbacks: events.count, allocated: report.bytes
    )
}

// Cancel the outer Swift caller after observing progress, as a user action would do.
private func cancellation(_ root: URL) async throws -> (entries: UInt64, delay: Double)? {
    let (stream, continuation) = AsyncStream<UInt64>.makeStream(bufferingPolicy: .bufferingOldest(1))
    let caller = Task {
        defer { continuation.finish() }
        return try await Scanner.scan(root) { update in
            if update.entries > 0 { continuation.yield(update.entries) }
        }
    }
    var iterator = stream.makeAsyncIterator()
    guard let entries = await iterator.next() else {
        // A very fast traversal can finish inside the Swift progress throttle.
        _ = try await caller.value
        return nil
    }
    let start = now()
    caller.cancel()
    do {
        _ = try await caller.value
        throw Failure("The cancelled caller returned a report.")
    } catch is CancellationError {
        return (entries, milliseconds(now() - start))
    }
}

private func statistics(_ name: String, _ samples: [Double]) {
    guard !samples.isEmpty else {
        print("\(name) unavailable")
        return
    }
    let sorted = samples.sorted()
    let count = sorted.count
    let median = (sorted[(count - 1) / 2] + sorted[count / 2]) / 2
    let p95 = sorted[Int(ceil(0.95 * Double(count))) - 1]
    print("\(name) (n=\(count)) median \(display(median)) ms, p95 \(display(p95)) ms")
}

@main
private enum Benchmark {
    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data("Benchmark failed. \(error)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        let setup = now()
        let root = try Fixture.create()
        let creation = milliseconds(now() - setup)
        let initialRSS = try peakMiB()
        print(
            "Generated \(Fixture.files) files in \(display(creation)) ms. Peak RSS so far \(display(initialRSS)) MiB."
        )
        let first = try await measure(root)
        let firstRSS = try peakMiB()
        print(
            "First scan \(display(first.total)) ms, \(first.allocated) allocated bytes. Peak RSS \(display(firstRSS)) MiB."
        )
        print(
            "First scan callbacks \(first.callbacks), first positive \(first.firstPositive.map(display) ?? "none") ms."
        )
        var warm = [Measurement]()
        for _ in 0..<(Fixture.stress ? 3 : 20) {
            let sample = try await measure(root)
            try require(sample.allocated == first.allocated, "Allocated byte total changed during the run.")
            warm.append(sample)
        }
        let warmRSS = try peakMiB()
        print("Warm scans (ms) " + warm.map { display($0.total) }.joined(separator: " "))
        statistics("Warm scans", warm.map(\.total))
        statistics("First Swift callback", warm.map(\.firstCallback))
        statistics("First nonzero Swift progress", warm.compactMap(\.firstPositive))
        print("Warm callback counts " + warm.map { String($0.callbacks) }.joined(separator: " "))
        print("Peak RSS through all complete scans \(display(warmRSS)) MiB.")
        var cancellations = [Double]()
        for _ in 0..<5 {
            if let sample = try await cancellation(root) {
                cancellations.append(sample.delay)
                print(
                    "Cancelled after \(sample.entries) observed entries, returned in \(display(sample.delay)) ms."
                )
            }
        }
        statistics("Caller cancellation", cancellations)
        print("Peak RSS for entire benchmark process \(display(try peakMiB())) MiB.")
    }
}
