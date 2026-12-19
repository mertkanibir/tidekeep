import Foundation

/// A deterministic, in-memory walkthrough. These names are never used as filesystem URLs.
public enum Sample {
    public static func report(now: Date = Date(), changed: Bool = false, removed: Set<String> = [])
        -> ScanReport
    {
        let gb: UInt64 = 1_000_000_000
        let mb: UInt64 = 1_000_000
        let projects: [(String, UInt64, UInt64, [(String, UInt64)])] = [
            ("Harbor", 12800, 31402, [("target", 8200), ("assets", 3900), ("src", 700)]),
            ("Northern Lights", 9600, 14480, [("Render.mov", 5400), ("Footage", 3200), ("Audio", 1000)]),
            ("DerivedData", 7600, 54048, [("Skylark", 4800), ("Boardwalk", 2800)]),
            ("Atlas", 5100, 33704, [("node_modules", 3100), ("public", 1400), ("dist", 600)]),
            ("Archive/Orbit", 3900, 3209, [("target", 2900), ("docs", 1000)]),
            ("Beacon", 2900, 8722, [(".build", 2100), ("Tests", 500), ("Sources", 300)]),
            ("Work/Orbit", 2100, 3811, [("target", 1700), ("assets", 400)]),
            ("Notes", 800, 830, [("Screenshots", 700), ("Drafts", 100)]),
        ]
        let records: [(String, String, String, UInt64, Int)] = [
            ("Harbor/target/debug/incremental", "Harbor", "cargo", 6200, 90),
            ("DerivedData/Skylark/Index.noindex", "Skylark", "xcode", 3400, 22),
            ("Atlas/node_modules", "Atlas", "node", 3100, 31),
            ("Archive/Orbit/target/debug/incremental", "Orbit", "cargo", 2400, changed ? 0 : 48),
            ("Beacon/.build", "Beacon", "swift", 2100, 9),
            ("Work/Orbit/target/debug/incremental", "Orbit", "cargo", 1100, 1),
        ]
        let candidates = records.enumerated().compactMap { pair -> Candidate? in
            let (index, record) = pair
            let (path, name, kind, amount, age) = record
            guard !removed.contains(path) else { return nil }
            let eligible = kind == "cargo" && age >= 14
            let reason =
                kind != "cargo" ? "Inspect in Finder" : eligible ? "Ready for review" : "Recently changed"
            return Candidate(
                path: path, project: name, kind: kind, bytes: amount * mb, logical: amount * mb,
                files: amount / 2, modified: Int64(now.timeIntervalSince1970) - Int64(age * 86400),
                eligible: eligible, reason: reason, fingerprint: "sample-\(index)-\(age)",
                device: 0, inode: UInt64(index + 1))
        }
        let items = projects.map { project -> Item in
            let (name, total, files, children) = project
            let deduction = records.filter { $0.0.hasPrefix(name + "/") && removed.contains($0.0) }
                .reduce(UInt64(0)) { $0 + $1.3 }
            return Item(
                path: name, bytes: (total - deduction) * mb, logical: (total - deduction) * mb,
                files: files - deduction / 2, directory: true,
                children: children.map { part in
                    let amount = part.1 - (part.0 == "target" ? deduction : 0)
                    return Item(
                        path: name + "/" + part.0, bytes: amount * mb, logical: amount * mb, files: 1,
                        directory: !part.0.contains(".mov"))
                })
        }.sorted { $0.bytes > $1.bytes }
        let files: [(String, UInt64)] = [
            ("Northern Lights/Render.mov", 5400), ("Harbor/assets/Water.exr", 1950),
            ("Northern Lights/Footage/Sea.mov", 1800), ("Atlas/public/Preview.mp4", 900),
            ("Northern Lights/Audio/Score.aiff", 645), ("Archive/Orbit/docs/Manual.pdf", 255),
            ("Beacon/Tests/Fixture.zip", 182), ("Notes/Screenshots/Board.png", 36),
        ]
        let large = files.map {
            Item(path: $0.0, bytes: $0.1 * mb, logical: $0.1 * mb, files: 1, directory: false)
        }
        let size = items.reduce(UInt64(0)) { $0 + $1.bytes }
        return ScanReport(
            status: "ok", message: "", root: "Sample Projects", rootDevice: 0, rootInode: 0,
            files: items.reduce(UInt64(0)) { $0 + $1.files }, folders: 6594,
            bytes: size, logical: size + 2 * gb, skipped: 0, complete: true,
            warnings: [], items: items, largeFiles: large, candidates: candidates)
    }
}
