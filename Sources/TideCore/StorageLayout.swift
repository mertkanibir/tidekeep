import CoreGraphics
import Foundation

public struct StorageSlice: Identifiable, Sendable, Equatable {
    public let id: Int
    public let item: Item?
    public let bytes: UInt64
    public let start: Double
    public let end: Double
    public var fraction: Double { end - start }

    /// Cap the number of arcs and fold the unreported tail into one exact remainder.
    public static func slices(_ items: [Item], total: UInt64, limit: Int = 8) -> [StorageSlice] {
        guard total > 0, limit > 0 else { return [] }
        let listed = items.filter { $0.bytes > 0 }.prefix(limit)
        var current: UInt64 = 0
        var slices: [StorageSlice] = []
        func add(_ item: Item?, _ bytes: UInt64) {
            guard bytes > 0 else { return }
            let next = current + bytes
            slices.append(
                StorageSlice(
                    id: slices.count, item: item, bytes: bytes,
                    start: Double(current) / Double(total), end: Double(next) / Double(total)))
            current = next
        }
        for (index, item) in listed.enumerated() {
            let remaining = total - current
            guard item.bytes <= remaining else { return [] }
            if index == limit - 1 && item.bytes < remaining { break }
            add(item, item.bytes)
        }
        add(nil, total - current)
        return slices
    }

    /// Recursively split the longer edge near the cumulative midpoint.
    public static func rectangles(_ slices: [StorageSlice], in bounds: CGRect) -> [CGRect] {
        guard !slices.isEmpty else { return [] }
        if slices.count == 1 { return [bounds] }
        let weight = slices.reduce(0.0) { $0 + Double($1.bytes) }
        var halfway = 1
        var best = Double.infinity
        var amount = 0.0
        for index in 1..<slices.count {
            amount += Double(slices[index - 1].bytes)
            let error = abs(weight * 0.5 - amount)
            if error < best {
                halfway = index
                best = error
            }
        }
        let a = Array(slices.prefix(halfway))
        let b = Array(slices.dropFirst(halfway))
        let fraction = a.reduce(0.0) { $0 + Double($1.bytes) } / weight
        let horizontal = bounds.width >= bounds.height
        let size = (horizontal ? bounds.width : bounds.height) * fraction
        let (left, right) = bounds.divided(atDistance: size, from: horizontal ? .minXEdge : .minYEdge)
        return rectangles(a, in: left) + rectangles(b, in: right)
    }
}
