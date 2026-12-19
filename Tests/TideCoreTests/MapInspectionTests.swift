import Foundation
import Testing
import TideCore

struct MapInspectionTests {
    private let root = ExecutionSamples.temporaryDirectory.appending(path: UUID().uuidString)
    private let manager = FileManager.default

    private func makeFolder(_ relative: String) throws -> URL {
        let folder = root.appending(path: relative, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func drillsPastCachedChildrenAndReturnsWithoutReplacingTheScan() async throws {
        defer { try? manager.removeItem(at: root) }
        let names = ["Studio", "Harbor #1", "Δelta", "100% local", "Sources", "Stills"]
        let leaf = try makeFolder(names.joined(separator: "/"))
        try Data(repeating: 1, count: 16_384).write(to: leaf.appending(path: "Sunrise.png"))
        try manager.createSymbolicLink(at: leaf.appending(path: "loop"), withDestinationURL: root)
        let original = try await Scanner.scan(root)
        #expect(original.complete)
        #expect(original.skipped == 1)
        #expect(original.files == 1)
        #expect(original.items.first?.children.first?.children.isEmpty == true)
        var trail = MapTrail()
        for (index, name) in names.enumerated() {
            let entries = trail.current?.items ?? original.items
            let item = try #require(entries.first)
            let relative = names.prefix(index + 1).joined(separator: "/")
            #expect(trail.title(item) == name)
            #expect(trail.relativePath(item) == relative)
            #expect(item.device == original.rootDevice && item.inode != nil)
            let path = trail.breadcrumbs(including: item)
            #expect(path.last?.path == relative)
            #expect(path.allSatisfy { $0.children.isEmpty })
            if item.children.isEmpty {
                let detail = try await MapInspection.scan(
                    root: root, report: original, relative: relative, breadcrumbs: path
                )
                #expect(detail.root == root.path + "/" + relative)
                #expect(detail.rootInode == item.inode)
                #expect(detail.skipped == 1)
                #expect(detail.largeFiles.isEmpty && detail.candidates.isEmpty)
                trail.enter(item, measured: detail)
            } else {
                trail.enter(item)
            }
            #expect(trail.path == relative)
            #expect(trail.current?.bytes == original.bytes)
        }
        let file = try #require(trail.current?.items.first)
        #expect(trail.relativePath(file) == names.joined(separator: "/") + "/Sunrise.png")
        trail.enter(file)
        #expect(trail.levels.count == 6)
        trail.returnTo(3)
        #expect(trail.path == "Studio/Harbor #1/Δelta")
        let fourth = try #require(trail.current?.items.first)
        #expect(trail.relativePath(fourth) == "Studio/Harbor #1/Δelta/100% local")
        trail.returnTo(0)
        #expect(trail.levels.isEmpty)
        #expect(try await Scanner.scan(root) == original)
    }

    @Test func anEmptyFolderStillHasAReachableBackPath() async throws {
        defer { try? manager.removeItem(at: root) }
        _ = try makeFolder("Studio/Empty")
        let report = try await Scanner.scan(root)
        let parent = try #require(report.items.first)
        let empty = try #require(parent.children.first)
        var trail = MapTrail()
        trail.enter(parent)
        let detail = try await MapInspection.scan(
            root: root, report: report, relative: empty.path, breadcrumbs: trail.breadcrumbs(including: empty)
        )
        trail.enter(empty, measured: detail)
        #expect(trail.path == "Studio/Empty")
        #expect(trail.current?.bytes == 0 && trail.current?.items.isEmpty == true)
        trail.returnTo(1)
        #expect(trail.current?.items == [empty])
    }

    @Test func linkedBytesStayScopedToOneLevelAndSubtreeCandidatesNeverEscape() async throws {
        defer { try? manager.removeItem(at: root) }
        let folder = try makeFolder("Studio/Project/node_modules")
        let earlierName = root.appending(path: "First.bin")
        try Data(repeating: 9, count: 8192).write(to: earlierName)
        try manager.linkItem(at: earlierName, to: folder.appending(path: "second.bin"))
        let original = try await Scanner.scan(root)
        let parent = try #require(original.items.first(where: { $0.directory }))
        let project = try #require(parent.children.first)
        #expect(project.bytes == 0)
        #expect(original.bytes > 0)
        #expect(!original.candidates.isEmpty)
        var trail = MapTrail()
        trail.enter(parent)
        let detail = try await MapInspection.scan(
            root: root, report: original, relative: project.path,
            breadcrumbs: trail.breadcrumbs(including: project)
        )
        #expect(detail.candidates.isEmpty && detail.largeFiles.isEmpty)
        trail.enter(project, measured: detail)
        #expect(trail.current?.bytes == original.bytes)
        #expect(trail.current?.folder.bytes == 0)
        trail.returnTo(1)
        #expect(trail.current?.bytes == 0)
        #expect(original.items.first?.path == "First.bin")
    }

    @Test func refusesReplacedAndRedirectedAncestors() async throws {
        defer { try? manager.removeItem(at: root) }
        _ = try makeFolder("Studio/Exports")
        let original = try await Scanner.scan(root)
        let first = try #require(original.items.first)
        let second = try #require(first.children.first)
        let old = root.appending(path: "Studio")
        let moved = root.appending(path: "Renamed")
        try manager.moveItem(at: old, to: moved)
        try manager.createSymbolicLink(at: old, withDestinationURL: moved)
        await #expect(throws: MapInspectionError.self) {
            try await MapInspection.scan(
                root: root, report: original, relative: second.path,
                breadcrumbs: [first, second])
        }
        try manager.removeItem(at: old)
        _ = try makeFolder("Studio/Exports")
        await #expect(throws: MapInspectionError.self) {
            try await MapInspection.scan(
                root: root, report: original, relative: second.path,
                breadcrumbs: [first, second])
        }
        await #expect(throws: ScanError.self) {
            try await Scanner.scan(old, expected: first)
        }
    }

    @Test func rejectsMissingIdentityBadComponentsAndOutOfScopeRoots() async throws {
        defer { try? manager.removeItem(at: root) }
        let child = try makeFolder("Studio/Exports")
        let report = try await Scanner.scan(root)
        let first = try #require(report.items.first)
        let second = try #require(first.children.first)
        let unstamped = Item(path: first.path, bytes: 0, logical: 0, files: 0, directory: true)
        let elsewhere = Item(
            path: first.path, bytes: 0, logical: 0, files: 0, directory: true,
            device: report.rootDevice &+ 1, inode: first.inode)
        for entry in [unstamped, elsewhere] {
            await #expect(throws: MapInspectionError.self) {
                try await MapInspection.scan(
                    root: root, report: report, relative: second.path,
                    breadcrumbs: [entry, second])
            }
        }
        for path in [
            "", "../Exports", "Studio/..", "Studio/./Exports", "/Studio/Exports",
            "Studio//Exports", "Studio/Exports/", "studio/Exports", "Studio/\0Exports",
        ] {
            await #expect(throws: MapInspectionError.self) {
                try await MapInspection.scan(
                    root: root, report: report, relative: path,
                    breadcrumbs: [first, second])
            }
        }
        await #expect(throws: MapInspectionError.self) {
            try await MapInspection.scan(
                root: child, report: report, relative: second.path,
                breadcrumbs: [first, second])
        }
        await #expect(throws: MapInspectionError.self) {
            try await MapInspection.scan(
                root: root, report: report, relative: second.path,
                breadcrumbs: [second])
        }
    }

    @Test func rejectsChangesEvenWhenFolderInodeMatches() async throws {
        defer { try? manager.removeItem(at: root) }
        let child = try makeFolder("Studio/Exports")
        let report = try await Scanner.scan(root)
        let first = try #require(report.items.first)
        let second = try #require(first.children.first)
        try Data("new".utf8).write(to: child.appending(path: "new.txt"))
        await #expect(throws: MapInspectionError.self) {
            try await MapInspection.scan(
                root: root, report: report, relative: second.path,
                breadcrumbs: [first, second])
        }
    }

    @Test func respectsCancellationBeforeAccess() async throws {
        let path = root
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await MapInspection.scan(
                root: path, report: Sample.report(),
                relative: "Harbor", breadcrumbs: [])
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!manager.fileExists(atPath: path.path))
    }
}

@Test func parentActionRemovesExactlyOneLiveLevel() {
    let example = Sample.report()
    var trail = MapTrail()
    for item in example.items.prefix(4) { trail.enter(item) }
    #expect(trail.levels.count == 4)
    for expectedDepth in [3, 2, 1, 0, 0] {
        trail.returnToParent()
        #expect(trail.levels.count == expectedDepth)
    }
}
