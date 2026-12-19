import Foundation

extension Planner {
    /// Decimal storage units. Shift the separator in the digit string so
    /// editing a target never rounds through a floating-point value.
    public enum Unit: String, CaseIterable, Sendable {
        case bytes = "B"
        case kilobytes = "KB"
        case megabytes = "MB"
        case gigabytes = "GB"
        case terabytes = "TB"
        case petabytes = "PB"
        case exabytes = "EB"

        private var places: Int {
            switch self {
            case .bytes: 0
            case .kilobytes: 3
            case .megabytes: 6
            case .gigabytes: 9
            case .terabytes: 12
            case .petabytes: 15
            case .exabytes: 18
            }
        }

        public static func suggested(for bytes: UInt64) -> Self {
            // UInt64 has at most 20 digits, so the largest group is EB.
            allCases[(String(bytes).count - 1) / 3]
        }

        public func text(for bytes: UInt64, locale: Locale) -> String {
            let digits = String(bytes)
            let padded = String(repeating: "0", count: max(0, places + 1 - digits.count)) + digits
            let whole = String(padded.dropLast(places))
            var fraction = padded.suffix(places)
            while fraction.last == "0" { fraction.removeLast() }
            return fraction.isEmpty ? whole : whole + (locale.decimalSeparator ?? ".") + fraction
        }

        public func bytes(from text: String, locale: Locale) -> UInt64? {
            let parts = text.components(separatedBy: locale.decimalSeparator ?? ".")
            guard parts.count <= 2,
                parts.allSatisfy({ part in
                    !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) }
                })
            else { return nil }
            let fraction = parts.count == 2 ? parts[1] : ""
            guard fraction.dropFirst(places).allSatisfy({ $0 == "0" }) else { return nil }
            let zeros = String(repeating: "0", count: max(0, places - fraction.count))
            let digits = parts[0] + fraction.prefix(places) + zeros
            guard let value = UInt64(digits), value > 0 else { return nil }
            return value
        }
    }

    /// One-based integer slider stops avoid rounding allocated bytes through
    /// Double. The upper end deliberately includes goals above this scan.
    public struct Scale: Sendable, Equatable {
        public let count: Int
        public let stepBytes: UInt64

        public init(eligibleBytes: UInt64) {
            // With no measurable allocation, offer a 10 GB range in 100 MB steps.
            guard eligibleBytes > 0 else {
                count = 100
                stepBytes = 100_000_000
                return
            }
            let minimum = (eligibleBytes - 1) / 100 + 1
            var magnitude: UInt64 = 1
            while magnitude * 10 < minimum { magnitude *= 10 }
            // Decimal 1, 2, 5 steps match the app's file size labels.
            let multiple: UInt64 =
                minimum <= magnitude ? 1 : minimum <= magnitude * 2 ? 2 : minimum <= magnitude * 5 ? 5 : 10
            let step = magnitude * multiple
            let needed = Int((eligibleBytes - 1) / step + 1)
            let desired = needed < 20 ? max(4, needed + 1) : ((needed + 19) / 10) * 10
            let limit = (UInt64.max - 1) / step + 1
            count = min(desired, Int(clamping: limit))
            stepBytes = step
        }

        public var presets: [UInt64] {
            [max(1, count / 5), count / 2, count * 4 / 5, count].map { bytes(at: $0) }
        }

        public var defaultBytes: UInt64 { bytes(at: count == 4 ? 1 : count / 2) }

        public func bytes(at index: Int) -> UInt64 {
            let stop = UInt64(min(count, max(1, index)))
            let result = stepBytes.multipliedReportingOverflow(by: stop)
            return result.overflow ? .max : result.partialValue
        }

        /// Round to the nearest stop, including a possibly shortened final step.
        public func index(for bytes: UInt64) -> Int {
            let lower = min(count, max(1, Int(clamping: bytes / stepBytes)))
            let start = self.bytes(at: lower)
            guard lower < count, bytes > start else { return lower }
            let end = self.bytes(at: lower + 1)
            return bytes - start < end - bytes ? lower : lower + 1
        }
    }
}
