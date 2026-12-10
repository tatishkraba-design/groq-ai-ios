import Foundation
import SQLite3

enum SQLValue {
    case int(Int64)
    case double(Double)
    case text(String)
    case null

    static func bool(_ value: Bool) -> SQLValue { .int(value ? 1 : 0) }
    static func date(_ value: Date) -> SQLValue { .double(value.timeIntervalSince1970) }
    static func optionalText(_ value: String?) -> SQLValue { value.map { .text($0) } ?? .null }
}

struct SQLiteError: LocalizedError {
    let message: String
    var errorDescription: String? { L("Ошибка локальной базы данных: ", "Local database error: ") + message }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Тонкая обёртка над системной библиотекой SQLite3 (без сторонних зависимостей).
final class SQLiteDatabase {
    private var handle: OpaquePointer?
    let fileURL: URL?
    private let lock = NSRecursiveLock()

    /// `fileURL == nil` — база в памяти (резервный режим).
    init(fileURL: URL?) throws {
        self.fileURL = fileURL
        let path = fileURL?.path ?? ":memory:"
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            handle = nil
            throw SQLiteError(message: message)
        }
        sqlite3_busy_timeout(handle, 3000)
        // Ограниченный кэш страниц (~2 МБ) — экономия оперативной памяти.
        try exec("PRAGMA journal_mode = WAL;")
        try exec("PRAGMA foreign_keys = ON; PRAGMA synchronous = NORMAL; PRAGMA cache_size = -2048; PRAGMA temp_store = MEMORY;")
        registerFunctions()
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    static func defaultURL() throws -> URL {
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var dir = base.appendingPathComponent("Database", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // История не попадает в iCloud-резервные копии: данные остаются только на устройстве.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir.appendingPathComponent("groqai.sqlite")
    }

    static func deleteFiles(at url: URL) {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(atPath: url.path + suffix)
        }
    }

    /// Размер файла базы вместе с журналом WAL.
    var fileSize: Int64 {
        guard let url = fileURL else { return 0 }
        var total: Int64 = 0
        for suffix in ["", "-wal", "-shm"] {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path + suffix),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    // MARK: - Выполнение

    func exec(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        var errorPointer: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &errorPointer) != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? errorMessage
            sqlite3_free(errorPointer)
            throw SQLiteError(message: message)
        }
    }

    func execute(_ sql: String, _ params: [SQLValue] = []) throws {
        try withStatement(sql, params) { statement in
            let rc = sqlite3_step(statement)
            guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw SQLiteError(message: errorMessage) }
        }
    }

    /// Вставка с возвратом rowid (атомарно под блокировкой).
    func insert(_ sql: String, _ params: [SQLValue]) throws -> Int64 {
        try withStatement(sql, params) { statement in
            guard sqlite3_step(statement) == SQLITE_DONE else { throw SQLiteError(message: errorMessage) }
            return sqlite3_last_insert_rowid(handle)
        }
    }

    func query<T>(_ sql: String, _ params: [SQLValue] = [], map: (SQLRow) throws -> T) throws -> [T] {
        try withStatement(sql, params) { statement in
            var rows: [T] = []
            while true {
                let rc = sqlite3_step(statement)
                if rc == SQLITE_ROW {
                    rows.append(try map(SQLRow(statement: statement)))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw SQLiteError(message: errorMessage)
                }
            }
            return rows
        }
    }

    func scalarInt(_ sql: String, _ params: [SQLValue] = []) throws -> Int64? {
        try query(sql, params) { $0.int64(0) }.first
    }

    func transaction(_ block: () throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE;")
        do {
            try block()
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    private func withStatement<R>(_ sql: String, _ params: [SQLValue], _ body: (OpaquePointer) throws -> R) throws -> R {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let prepared = statement else {
            sqlite3_finalize(statement)
            throw SQLiteError(message: errorMessage)
        }
        defer { sqlite3_finalize(prepared) }
        for (index, param) in params.enumerated() {
            let position = Int32(index + 1)
            let rc: Int32
            switch param {
            case .int(let value): rc = sqlite3_bind_int64(prepared, position, value)
            case .double(let value): rc = sqlite3_bind_double(prepared, position, value)
            case .text(let value): rc = sqlite3_bind_text(prepared, position, value, -1, sqliteTransient)
            case .null: rc = sqlite3_bind_null(prepared, position)
            }
            guard rc == SQLITE_OK else { throw SQLiteError(message: errorMessage) }
        }
        return try body(prepared)
    }

    private var errorMessage: String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
    }

    /// Регистро- и диакритико-независимый поиск подстроки (встроенный LIKE не поддерживает кириллицу).
    private func registerFunctions() {
        sqlite3_create_function_v2(handle, "contains_ci", 2, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, argc, argv in
            guard argc == 2, let argv = argv,
                  let hayPointer = sqlite3_value_text(argv[0]),
                  let needlePointer = sqlite3_value_text(argv[1]) else {
                sqlite3_result_int(context, 0)
                return
            }
            let haystack = String(cString: hayPointer)
            let needle = String(cString: needlePointer)
            let found = haystack.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            sqlite3_result_int(context, found ? 1 : 0)
        }, nil, nil, nil)
    }
}

struct SQLRow {
    let statement: OpaquePointer

    func string(_ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    func optionalString(_ index: Int32) -> String? {
        sqlite3_column_type(statement, index) == SQLITE_NULL ? nil : string(index)
    }

    func int64(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
    func int(_ index: Int32) -> Int { Int(sqlite3_column_int64(statement, index)) }
    func bool(_ index: Int32) -> Bool { sqlite3_column_int64(statement, index) != 0 }
    func double(_ index: Int32) -> Double { sqlite3_column_double(statement, index) }
    func date(_ index: Int32) -> Date { Date(timeIntervalSince1970: double(index)) }
}
