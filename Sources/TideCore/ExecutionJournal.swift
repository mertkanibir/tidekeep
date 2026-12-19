import Darwin
import Foundation
import SQLite3

/// A receipt is committed once before each move and once after its outcome is known.
/// On a crash the pending item stays uncertain. No recovery code replays a request.
struct ExecutionJournal: Sendable {
    private let directory: URL

    static func local() throws -> ExecutionJournal {
        guard
            let support = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first
        else { throw CleanupError.journal }
        return try ExecutionJournal(directory: support.appending(path: "Tidekeep/Receipts-v1"))
    }

    init(directory: URL) throws {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw CleanupError.journal
        }
        try connection { db in
            try Self.run(
                db,
                """
                CREATE TABLE IF NOT EXISTS receipts (
                    id TEXT PRIMARY KEY,
                    timestamp REAL NOT NULL,
                    payload BLOB NOT NULL
                ) STRICT;
                """)
            try Self.run(db, "DELETE FROM receipts WHERE timestamp < unixepoch('now', '-30 days');")
        }
    }

    func store(_ receipt: CleanupReceipt, new: Bool) throws {
        guard let payload = try? JSONEncoder().encode(receipt) else { throw CleanupError.journal }
        try connection { db in
            let sql =
                new
                ? "INSERT INTO receipts(id, timestamp, payload) VALUES (?1, ?2, ?3);"
                : "UPDATE receipts SET timestamp = ?2, payload = ?3 WHERE id = ?1;"
            try Self.statement(db, sql) { stmt in
                try receipt.id.uuidString.withCString { id in
                    try payload.withUnsafeBytes { buffer in
                        guard let length = Int32(exactly: buffer.count),
                            sqlite3_bind_text(stmt, 1, id, -1, nil) == SQLITE_OK,
                            sqlite3_bind_double(stmt, 2, receipt.createdAt.timeIntervalSince1970) == SQLITE_OK,
                            sqlite3_bind_blob(stmt, 3, buffer.baseAddress, length, nil) == SQLITE_OK
                        else { throw CleanupError.journal }
                        defer { sqlite3_clear_bindings(stmt) }
                        let result = sqlite3_step(stmt)
                        if new && result == SQLITE_CONSTRAINT { throw CleanupError.used }
                        guard result == SQLITE_DONE, sqlite3_changes(db) == 1 else {
                            throw CleanupError.journal
                        }
                    }
                }
            }
        }
    }

    func history() throws -> [CleanupReceipt] {
        try connection { db in
            let sql = """
                SELECT payload FROM receipts WHERE timestamp >= unixepoch('now', '-30 days')
                ORDER BY timestamp DESC, rowid DESC;
                """
            return try Self.statement(db, sql) { stmt in
                var result: [CleanupReceipt] = []
                while true {
                    let status = sqlite3_step(stmt)
                    if status == SQLITE_DONE { return result }
                    guard status == SQLITE_ROW, let ptr = sqlite3_column_blob(stmt, 0)
                    else { throw CleanupError.journal }
                    let payload = Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 0)))
                    guard let receipt = try? JSONDecoder().decode(CleanupReceipt.self, from: payload)
                    else { throw CleanupError.journal }
                    result.append(receipt)
                }
            }
        }
    }

    /// One serial writer across windows and even separate app processes.
    /// The kernel releases this advisory lease if the process exits.
    func acquireWriter() throws -> Int32 {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw CleanupError.journal }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), (info.st_mode & 0o077) == 0 else {
            close(fd)
            throw CleanupError.journal
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(fd)
            throw busy ? CleanupError.busy : CleanupError.journal
        }
        return fd
    }

    func clear() throws {
        let lease = try acquireWriter()
        defer { close(lease) }
        try connection { db in try Self.run(db, "DELETE FROM receipts;") }
    }

    private func connection<Value>(_ body: (OpaquePointer) throws -> Value) throws -> Value {
        var info = stat()
        guard lstat(directory.path, &info) == 0,
            (info.st_mode & S_IFMT) == S_IFDIR,
            info.st_uid == geteuid(), (info.st_mode & 0o077) == 0
        else { throw CleanupError.journal }

        var handle: OpaquePointer?
        let url = directory.appending(path: "activity.sqlite3")
        let options = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW
        let result = sqlite3_open_v2(url.path, &handle, options, nil)
        defer { if let handle { sqlite3_close_v2(handle) } }
        guard result == SQLITE_OK, let db = handle else { throw CleanupError.journal }
        sqlite3_busy_timeout(db, 1_000)
        try Self.run(
            db,
            """
            PRAGMA trusted_schema = OFF;
            PRAGMA journal_mode = DELETE;
            PRAGMA synchronous = EXTRA;
            PRAGMA fullfsync = ON;
            PRAGMA secure_delete = ON;
            """)
        return try body(db)
    }

    private static func statement<Value>(
        _ db: OpaquePointer, _ sql: String, _ body: (OpaquePointer) throws -> Value
    ) throws -> Value {
        var handle: OpaquePointer?
        let result = sqlite3_prepare_v2(db, sql, -1, &handle, nil)
        defer { if let handle { sqlite3_finalize(handle) } }
        guard result == SQLITE_OK, let handle else { throw CleanupError.journal }
        return try body(handle)
    }

    private static func run(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw CleanupError.journal }
    }
}
