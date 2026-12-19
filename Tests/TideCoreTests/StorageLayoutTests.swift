import Foundation
import Testing
import TideCore

@Test func storageMapPreservesAreaAndTotals() {
    let report = Sample.report()
    for cap in 1...10 {
        let slices = StorageSlice.slices(report.items, total: report.bytes, limit: cap)
        #expect(slices.count <= cap)
        #expect(slices.first?.start == 0)
        #expect(slices.last?.end == 1)
        #expect(slices.reduce(UInt64(0)) { $0 + $1.bytes } == report.bytes)
        let box = CGRect(x: 0, y: 0, width: 930, height: 282)
        let boxes = StorageSlice.rectangles(slices, in: box)
        for (slice, cell) in zip(slices, boxes) {
            #expect(abs(cell.width * cell.height - slice.fraction * box.width * box.height) < 0.0001)
        }
    }
}

@Test func unlistedBytesAndVeryLargeFiles() {
    let tiny = Item(path: "small", bytes: 21, logical: 21, files: 1, directory: false)
    let rest = StorageSlice.slices([tiny], total: UInt64.max)
    #expect(rest.last?.bytes == UInt64.max - 21)
    #expect(rest.last?.item == nil)
    #expect(StorageSlice.slices([], total: 0).isEmpty)
    #expect(StorageSlice.slices([tiny], total: 5).isEmpty)
}
