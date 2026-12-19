import CTideEngine
import Foundation

public enum ReviewGate {
    /// A zero result means the model allows proceeding to the next native check.
    public static func firstBlocker(_ evidence: UInt16) -> UInt16 {
        tide_review_gate_v1(evidence)
    }
}

public struct ScanProgress: Sendable, Equatable {
    public let entries: UInt64
    public let bytes: UInt64
}

public enum ScanError: LocalizedError, Sendable {
    case invalidLocation, unreadable, malformed
    case engine(String)

    public var errorDescription: String? {
        switch self {
        case .invalidLocation: "Choose a local folder you can read."
        case .unreadable: "The scan engine returned no results."
        case .malformed: "Tidekeep couldn’t validate the scan. No changes were made."
        case .engine(let message): message
        }
    }
}

// The C callback is synchronous on the scanning thread. No other thread touches this box.
private final class ProgressSink {
    var next = ContinuousClock.now
    let emit: @Sendable (ScanProgress) -> Void
    init(_ emit: @escaping @Sendable (ScanProgress) -> Void) { self.emit = emit }
    func receive(_ entries: UInt64, _ bytes: UInt64) -> Bool {
        guard !Task.isCancelled else { return false }
        if ContinuousClock.now >= next {
            next = .now.advanced(by: .milliseconds(80))
            emit(ScanProgress(entries: entries, bytes: bytes))
        }
        return true
    }
}

public enum Scanner {
    public static func scan(
        _ folder: URL, expected: Item? = nil, onProgress: @escaping @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanReport {
        guard folder.isFileURL, !folder.path.contains("\0") else { throw ScanError.invalidLocation }
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let sink = ProgressSink(onProgress)
            let bytes: Data = try withExtendedLifetime(sink) {
                let context = Unmanaged.passUnretained(sink).toOpaque()
                return try folder.withUnsafeFileSystemRepresentation { path in
                    guard let path else { throw ScanError.invalidLocation }
                    let callback: TideProgress = { count, allocated, context in
                        guard let context else { return false }
                        let sink = Unmanaged<ProgressSink>.fromOpaque(context).takeUnretainedValue()
                        return sink.receive(count, allocated)
                    }
                    let ptr: UnsafeMutablePointer<CChar>?
                    if let expected {
                        guard expected.directory, let device = expected.device, let inode = expected.inode,
                            inode > 0
                        else { throw ScanError.invalidLocation }
                        ptr = tide_scan_folder(path, device, inode, callback, context)
                    } else {
                        ptr = tide_scan(path, callback, context)
                    }
                    guard let ptr else { throw ScanError.unreadable }
                    defer { tide_free(ptr) }
                    return Data(bytes: ptr, count: strlen(ptr))
                }
            }
            try Task.checkCancellation()
            guard let report = try? JSONDecoder().decode(ScanReport.self, from: bytes) else {
                throw ScanError.malformed
            }
            switch report.status {
            case "cancelled": throw CancellationError()
            case "ok": return report
            case "error": throw ScanError.engine(report.message)
            default: throw ScanError.malformed
            }
        }
        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            task.cancel()
        }
    }
}
