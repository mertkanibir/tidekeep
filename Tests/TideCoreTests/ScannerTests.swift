import Foundation
import Testing
import TideCore

@Test func scalarGateIsExhaustive() {
    for bits in UInt16.min...UInt16.max {
        let answer = ReviewGate.firstBlocker(bits)
        let expected: UInt16 = bits >= 4096 ? 13 : bits == 4095 ? 0 :
            UInt16((~bits).trailingZeroBitCount + 1)
        if answer != expected {
            Issue.record("Unexpected gate value for \(bits)")
            return
        }
    }
}

@Test func scanBridgePreservesUnicodeAndReadsOnlyTheFixture() async throws {
    let manager = FileManager.default
    let parent = manager.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent(UUID().uuidString)
    let root = parent.appendingPathComponent("Harbor", isDirectory: true)
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: parent) }
    try Data(repeating: 8, count: 8000).write(to: parent.appendingPathComponent("outside"))
    let name = "Δ海⚓️.swift"
    try Data("Beacon".utf8).write(to: root.appendingPathComponent(name))
    let report = try await Scanner.scan(root)
    #expect(report.files == 1)
    #expect(report.items.first?.path == name)
    #expect(report.logical == 6)
    #expect(report.candidates.isEmpty)
    #expect(try manager.contentsOfDirectory(atPath: root.path) == [name])
}

@Test func scanRejectsNonLocalInputs() async {
    await #expect(throws: ScanError.self) {
        _ = try await Scanner.scan(URL(string: "https://example.invalid/")!)
    }
}
