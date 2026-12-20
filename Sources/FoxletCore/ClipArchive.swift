import CryptoKit
import Darwin
import Foundation
import SQLite3

/// A page contains previews. Always resolve the ID before using the original
/// clipboard bytes. A page boundary has no bearing on how long an item is kept.
public struct ClipPage: Sendable {
    public let items: [Clip]
    public let total: Int
}

/// Text searches may scan years of saved text. Use a short-lived read-only
/// connection on a separate actor, interrupting SQL when the query changes.
public actor ClipSearch {
    public init() {}

    public func page(in paths: StorePaths, query: String, type: ClipType? = nil,
                     pins: Bool = false, offset: Int = 0, count: Int = 64) throws -> ClipPage {
        try Task.checkCancellation()
        let reader = try ClipArchive(reading: paths)
        return try reader.page(query: query, type: type, pins: pins, offset: offset, count: count)
    }
}

/// One connection per owner. The UI only reads a page of previews at a time.
/// Original text and image bytes are off the common browsing and sorting path.
public final class ClipArchive {
    public enum Failure: LocalizedError {
        case database(String), damaged, incompatible, conflictingHistory, missing
        public var errorDescription: String? {
            switch self {
            case .database(let reason): return "Clipboard storage failed. \(reason)"
            case .damaged: return "The saved clipboard could not be read."
            case .incompatible: return "This clipboard needs a newer version of Foxlet."
            case .conflictingHistory: return "Two different clipboard archives were found. Both were kept."
            case .missing: return "This copy is no longer available."
            }
        }
    }

    private let paths: StorePaths
    private var db: OpaquePointer?
    private var openedFile: (device: dev_t, inode: ino_t)?
    private let encoder = PropertyListEncoder()
    private let decoder = PropertyListDecoder()

    private static func filePath(_ paths: StorePaths) throws -> String {
        // Foundation shortens /private/var back to /var on macOS. Resolve
        // only the parent with realpath so SQLite can reject a linked file.
        guard let parent = realpath(paths.base.path, nil) else { throw Failure.damaged }
        defer { free(parent) }
        return String(cString: parent) + "/" + paths.clips.lastPathComponent
    }

    fileprivate init(reading paths: StorePaths) throws {
        self.paths = paths
        let file = try Self.filePath(paths)
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(file, &db, flags, nil) == SQLITE_OK else { throw databaseError() }
        sqlite3_busy_timeout(db, 1000)
        sqlite3_progress_handler(db, 500, { _ in Task.isCancelled ? 1 : 0 }, nil)
        try execute("PRAGMA temp_store = MEMORY")
    }

    public init(paths: StorePaths) throws {
        self.paths = paths
        encoder.outputFormat = .binary
        try StorePaths.privateDirectory(paths.base)
        // Set the mode before SQLite can write any data or create a journal.
        let file = try Self.filePath(paths)
        let fd = open(file, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd >= 0 { close(fd) }
        else if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var info = stat()
        guard lstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, lchmod(file, 0o600) == 0 else {
            throw Failure.damaged
        }
        openedFile = (info.st_dev, info.st_ino)
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(file, &db, flags, nil) == SQLITE_OK else {
            throw databaseError()
        }
        sqlite3_busy_timeout(db, 1000)
        try execute("PRAGMA foreign_keys = ON")
        try execute("PRAGMA temp_store = MEMORY")
        try execute("PRAGMA secure_delete = ON")
        try execute("PRAGMA synchronous = FULL")
        let version = try number("PRAGMA user_version")
        guard version == 0 || version == 1 else { throw Failure.incompatible }
        if version == 0 {
            guard try number("SELECT COUNT(*) FROM sqlite_schema") == 0 else { throw Failure.damaged }
            try execute("PRAGMA auto_vacuum = FULL")
            try createAndMigrate()
        }
        try finishMigration()
    }

    deinit { sqlite3_close_v2(db) }

    private func createAndMigrate() throws {
        let legacy = try legacyHistory()
        try transaction {
            try execute("""
                CREATE TABLE clips(
                  id TEXT NOT NULL PRIMARY KEY, digest BLOB NOT NULL UNIQUE,
                  position INTEGER NOT NULL UNIQUE, kind TEXT NOT NULL,
                  pinned INTEGER NOT NULL, added REAL NOT NULL, source TEXT NOT NULL,
                  preview TEXT NOT NULL, urls BLOB NOT NULL
                )
                """)
            try execute("CREATE INDEX display_order ON clips(pinned DESC, position DESC)")
            try execute("CREATE INDEX type_order ON clips(kind, pinned DESC, position DESC)")
            try execute("""
                CREATE TABLE contents(
                  id TEXT NOT NULL PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
                  body TEXT NOT NULL, image BLOB
                )
                """)
            try execute("""
                CREATE TABLE search(
                  id TEXT NOT NULL PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
                  body TEXT NOT NULL, source TEXT NOT NULL, display TEXT NOT NULL
                )
                """)
            for clip in legacy.items.reversed() {
                try insert(clip, digest: fingerprint(clip))
            }
            try execute("PRAGMA user_version = 1")
        }
    }

    private func legacyHistory() throws -> ClipHistory {
        guard FileManager.default.fileExists(atPath: paths.legacyClips.path) else { return ClipHistory() }
        return try decoder.decode(ClipHistory.self, from: Data(contentsOf: paths.legacyClips))
    }

    // A crash between COMMIT and unlink leaves two copies. Only retire the old
    // file after checking every original, pin, timestamp and position on disk.
    private func finishMigration() throws {
        guard FileManager.default.fileExists(atPath: paths.legacyClips.path) else { return }
        let legacy = try legacyHistory()
        let ids = try query("SELECT id FROM clips ORDER BY position DESC") { try Self.string($0, 0) }
        guard ids == legacy.items.map({ $0.id.uuidString }) else { throw Failure.conflictingHistory }
        for item in legacy.items {
            guard try original(item.id) == item else { throw Failure.conflictingHistory }
        }
        try FileManager.default.removeItem(at: paths.legacyClips)
    }

    /// Enabling persistence merges the session in a single transaction.
    public func importSession(_ history: ClipHistory) throws {
        guard !history.items.isEmpty else { return }
        try transaction {
            for item in history.items.reversed() { _ = try upsert(item, mergePin: true) }
        }
    }

    @discardableResult
    public func record(_ clip: Clip) throws -> UUID {
        try transaction { try upsert(clip, mergePin: false) }
    }

    private func upsert(_ clip: Clip, mergePin: Bool) throws -> UUID {
        let key = fingerprint(clip)
        let matches = try query("SELECT id FROM clips WHERE digest = ?", [.blob(key)]) {
            try Self.uuid($0)
        }
        guard let id = matches.first else {
            try insert(clip, digest: key)
            return clip.id
        }
        guard try original(id).matches(clip) else { throw Failure.damaged }
        try promote(id, source: clip.source, added: clip.added)
        if mergePin && clip.pinned { try setPinned(true, id: id) }
        return id
    }

    public func touch(_ id: UUID, at date: Date = Date()) throws {
        try execute("""
            UPDATE clips SET position = (SELECT MAX(position) + 1 FROM clips), added = ? WHERE id = ?
            """, [.date(date), .id(id)])
        try requireChange()
    }

    private func promote(_ id: UUID, source: String, added: Date) throws {
        try touch(id, at: added)
        try execute("UPDATE clips SET source = ? WHERE id = ?", [.text(source), .id(id)])
        try execute("UPDATE search SET source = ? WHERE id = ?", [.text(Self.fold(source)), .id(id)])
    }

    private func insert(_ clip: Clip, digest: Data) throws {
        guard clip.size > 0, (clip.type == .image) == (clip.image != nil) else { throw Failure.damaged }
        try execute("""
            INSERT INTO clips(id, digest, position, kind, pinned, added, source, preview, urls)
            VALUES (?, ?, (SELECT COALESCE(MAX(position), 0) + 1 FROM clips), ?, ?, ?, ?, ?, ?)
            """, [.id(clip.id), .blob(digest), .text(clip.type.rawValue), .int(clip.pinned ? 1 : 0),
                  .date(clip.added), .text(clip.source), .text(String(clip.text.prefix(500))),
                  .blob(try encoder.encode(clip.urls))])
        try execute("INSERT INTO contents(id, body, image) VALUES (?, ?, ?)",
                    [.id(clip.id), .text(clip.text), clip.image.map(Value.blob) ?? .null])
        try execute("INSERT INTO search(id, body, source, display) VALUES (?, ?, ?, ?)",
                    [.id(clip.id), .text(Self.fold(clip.text)), .text(Self.fold(clip.source)),
                     .text(Self.fold(clip.displayText))])
    }

    /// Match Clip.matches, independent of source, pin, timestamp and record ID.
    private func fingerprint(_ clip: Clip) -> Data {
        var hash = SHA256()
        for field in [clip.type.rawValue, clip.text] + clip.urls.map(\.absoluteString) {
            let bytes = Data(field.precomposedStringWithCanonicalMapping.utf8)
            var length = UInt64(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { hash.update(bufferPointer: $0) }
            hash.update(data: bytes)
        }
        if let image = clip.image { hash.update(data: image) }
        return Data(hash.finalize())
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }

    public func setPinned(_ pinned: Bool, id: UUID) throws {
        try execute("UPDATE clips SET pinned = ? WHERE id = ?", [.int(pinned ? 1 : 0), .id(id)])
        try requireChange()
    }

    public func remove(_ id: UUID) throws {
        try execute("DELETE FROM clips WHERE id = ?", [.id(id)])
        try requireChange()
    }

    public func clearUnpinned() throws {
        try execute("DELETE FROM clips WHERE pinned = 0")
    }

    /// Only called after explicit confirmation in Privacy settings.
    public func deleteArchive() throws {
        var current = stat()
        guard db != nil, let openedFile,
              lstat(paths.clips.path, &current) == 0, current.st_mode & S_IFMT == S_IFREG,
              current.st_dev == openedFile.device, current.st_ino == openedFile.inode,
              !FileManager.default.fileExists(atPath: paths.legacyClips.path) else {
            throw Failure.conflictingHistory
        }
        guard unlink(paths.clips.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        sqlite3_close_v2(db)
        db = nil
    }

    public var hasUnpinned: Bool {
        get throws { try number("SELECT EXISTS(SELECT 1 FROM clips WHERE pinned = 0)") != 0 }
    }

    public func recent() throws -> [Clip] {
        try query("SELECT \(Self.columns) FROM clips ORDER BY position DESC LIMIT 3", map: preview)
    }

    public func page(query text: String = "", type: ClipType? = nil, pins: Bool = false,
                     offset: Int = 0, count: Int = 64) throws -> ClipPage {
        var filters = [String](), args = [Value]()
        if let type {
            filters.append("kind = ?")
            args.append(.text(type.rawValue))
        }
        if pins { filters.append("pinned = 1") }
        if !text.trimmed.isEmpty {
            filters.append("""
                id IN (SELECT id FROM search WHERE instr(body, ?) OR instr(source, ?) OR instr(display, ?))
                """)
            args += Array(repeating: .text(Self.fold(text.trimmed)), count: 3)
        }
        let predicate = filters.isEmpty ? "" : " WHERE " + filters.joined(separator: " AND ")
        let total = try number("SELECT COUNT(*) FROM clips" + predicate, args)
        let items = try query("""
            SELECT \(Self.columns) FROM clips\(predicate)
            ORDER BY pinned DESC, position DESC LIMIT ? OFFSET ?
            """, args + [.int(max(1, count)), .int(max(0, offset))], map: preview)
        return ClipPage(items: items, total: total)
    }

    private static let columns = "id, kind, pinned, added, source, preview, urls"
    private func preview(_ row: OpaquePointer) throws -> Clip {
        guard let type = ClipType(rawValue: try Self.string(row, 1)) else { throw Failure.damaged }
        var clip = Clip(text: "", source: try Self.string(row, 4))
        clip.id = try Self.uuid(row)
        clip.type = type
        clip.pinned = sqlite3_column_int(row, 2) != 0
        clip.added = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(row, 3))
        clip.text = try Self.string(row, 5)
        clip.urls = try decoder.decode([URL].self, from: Self.data(row, 6))
        return clip
    }

    public func original(_ id: UUID) throws -> Clip {
        let rows = try query("""
            SELECT \(Self.columns), body, image FROM clips JOIN contents USING(id) WHERE id = ?
            """, [.id(id)]) { row -> Clip in
            var clip = try preview(row)
            clip.text = try Self.string(row, 7)
            if clip.type == .image { clip.image = try Self.data(row, 8) }
            return clip
        }
        guard let clip = rows.first else { throw Failure.missing }
        return clip
    }

    // MARK: - SQLite

    private enum Value {
        case null, text(String), int(Int), date(Date), blob(Data)
        static func id(_ value: UUID) -> Self { .text(value.uuidString) }

        func bind(_ statement: OpaquePointer, at index: Int32) -> Int32 {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            switch self {
            case .null: return sqlite3_bind_null(statement, index)
            case .int(let value): return sqlite3_bind_int64(statement, index, Int64(value))
            case .date(let value): return sqlite3_bind_double(statement, index, value.timeIntervalSinceReferenceDate)
            case .text(let value):
                // An explicit length keeps embedded NULs in copied strings.
                guard let length = Int32(exactly: value.utf8.count) else { return SQLITE_TOOBIG }
                return value.withCString { sqlite3_bind_text(statement, index, $0, length, transient) }
            case .blob(let value):
                guard let length = Int32(exactly: value.count) else { return SQLITE_TOOBIG }
                if length == 0 { return sqlite3_bind_zeroblob(statement, index, 0) }
                return value.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, length, transient) }
            }
        }
    }

    private static func uuid(_ row: OpaquePointer) throws -> UUID {
        guard let id = UUID(uuidString: try string(row, 0)) else { throw Failure.damaged }
        return id
    }

    private static func string(_ row: OpaquePointer, _ column: Int32) throws -> String {
        guard let bytes = sqlite3_column_text(row, column) else { throw Failure.damaged }
        let length = Int(sqlite3_column_bytes(row, column))
        return String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    private static func data(_ row: OpaquePointer, _ column: Int32) throws -> Data {
        guard sqlite3_column_type(row, column) == SQLITE_BLOB else { throw Failure.damaged }
        let length = Int(sqlite3_column_bytes(row, column))
        if length == 0 { return Data() }
        guard let bytes = sqlite3_column_blob(row, column) else { throw Failure.damaged }
        return Data(bytes: bytes, count: length)
    }

    private func databaseError() -> Failure {
        guard let db else { return .damaged }
        return .database(String(cString: sqlite3_errmsg(db)))
    }

    private func requireChange() throws {
        guard sqlite3_changes(db) == 1 else { throw Failure.missing }
    }

    private func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let value = try body()
            try execute("COMMIT")
            return value
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func execute(_ sql: String, _ args: [Value] = []) throws {
        _ = try query(sql, args) { _ in () }
    }

    private func number(_ sql: String, _ args: [Value] = []) throws -> Int {
        let values = try query(sql, args) { Int(sqlite3_column_int64($0, 0)) }
        guard let value = values.first else { throw Failure.damaged }
        return value
    }

    private func query<T>(_ sql: String, _ args: [Value] = [], map: (OpaquePointer) throws -> T) throws -> [T] {
        var handle: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, sql, -1, &handle, nil) == SQLITE_OK, let statement = handle else {
            throw databaseError()
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_parameter_count(statement) == args.count else { throw Failure.damaged }
        for (index, value) in args.enumerated() {
            guard value.bind(statement, at: Int32(index + 1)) == SQLITE_OK else { throw databaseError() }
        }
        var results = [T]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: results.append(try map(statement))
            case SQLITE_DONE: return results
            default: throw databaseError()
            }
        }
    }
}
