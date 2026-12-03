import Foundation
import CSQLite
import Darwin

public struct DataToolError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public final class Database: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()
    public let url: URL
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL? = nil) throws {
        let directory = ProcessInfo.processInfo.environment["QINGBOX_DATA_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.qingbox.desktop")
        self.url = url ?? directory.appendingPathComponent("qingbox.sqlite3")
        try FileManager.default.createDirectory(at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existed = FileManager.default.fileExists(atPath: self.url.path)
        guard sqlite3_open_v2(self.url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw DataToolError("无法打开轻匣数据库") }
        sqlite3_busy_timeout(handle, 3000)
        do {
            if existed {
                let hasSettings = try !query("SELECT name FROM sqlite_master WHERE type='table' AND name='settings'").isEmpty
                let migrated = hasSettings ? try value("native:database-migration-v1") != nil : false
                if !migrated { try backup() }
            }
            try execute("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY,value TEXT NOT NULL)")
            try execute("CREATE TABLE IF NOT EXISTS plugin_data(plugin_id TEXT NOT NULL,key TEXT NOT NULL,value TEXT NOT NULL,PRIMARY KEY(plugin_id,key))")
            try execute("CREATE TABLE IF NOT EXISTS clipboard_history(id INTEGER PRIMARY KEY AUTOINCREMENT,kind TEXT NOT NULL,fingerprint TEXT NOT NULL UNIQUE,data BLOB NOT NULL,preview TEXT NOT NULL,thumbnail BLOB NOT NULL,width INTEGER NOT NULL,height INTEGER NOT NULL,created_at INTEGER NOT NULL,bytes INTEGER NOT NULL)")
            try execute("CREATE INDEX IF NOT EXISTS clipboard_history_recent ON clipboard_history(created_at DESC,id DESC)")
            try set("true", for: "native:database-migration-v1")
            if try value("clipboard:initialized") == nil {
                try execute("INSERT OR IGNORE INTO settings(key,value) VALUES('plugin_shortcut:clipboard-history:open','Alt+Shift+V')")
                try set("true", for: "clipboard:initialized")
            }
        } catch { sqlite3_close(handle); handle = nil; throw error }
    }
    deinit { sqlite3_close(handle) }

    private func backup() throws {
        let backupURL = url.appendingPathExtension("before-swift.bak")
        if Self.validBackup(backupURL) { return }
        let temporary = url.appendingPathExtension("backup-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at:temporary) }
        var destination: OpaquePointer?
        guard sqlite3_open(temporary.path, &destination) == SQLITE_OK else { sqlite3_close(destination); throw DataToolError("无法创建迁移前数据库备份") }
        defer { sqlite3_close(destination) }
        guard let backup = sqlite3_backup_init(destination, "main", handle, "main") else { throw DataToolError("无法启动数据库在线备份") }
        var status: Int32 = SQLITE_OK
        for _ in 0..<400 {
            status = sqlite3_backup_step(backup, 256)
            if status == SQLITE_DONE { break }
            if status == SQLITE_BUSY || status == SQLITE_LOCKED { Thread.sleep(forTimeInterval: 0.01) }
            else if status != SQLITE_OK { break }
        }
        let finish = sqlite3_backup_finish(backup)
        guard status == SQLITE_DONE && finish == SQLITE_OK else { throw DataToolError("数据库在线备份未完成，本次不迁移") }
        sqlite3_close(destination); destination = nil
        guard Self.validBackup(temporary), rename(temporary.path, backupURL.path) == 0 else { throw DataToolError("无法确认并保存迁移前数据库备份，本次不迁移") }
    }
    private static func validBackup(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath:url.path) else { return false }
        var connection: OpaquePointer?
        guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(connection); return false }
        defer { sqlite3_close(connection) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(connection, "PRAGMA quick_check", -1, &statement, nil) == SQLITE_OK else { return false }
        let sound = sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_text(statement,0).map { String(cString:$0) == "ok" } == true
        sqlite3_finalize(statement); statement = nil
        guard sound, sqlite3_prepare_v2(connection, "SELECT name FROM sqlite_master WHERE type='table' AND name='settings'", -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW
    }
    public func value(_ key: String) throws -> String? { try query("SELECT value FROM settings WHERE key=?", [key]).first?["value"] as? String }
    public func set(_ value: String?, for key: String) throws {
        if let value { try execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", [key,value]) }
        else { try execute("DELETE FROM settings WHERE key=?", [key]) }
    }
    public func pluginValue(pluginID: String, key: String) throws -> Any? {
        guard let value = try query("SELECT value FROM plugin_data WHERE plugin_id=? AND key=?", [pluginID,key]).first?["value"] as? String else { return nil }
        return try JSONSerialization.jsonObject(with: Data(value.utf8), options: [.fragmentsAllowed])
    }
    public func setPluginValue(_ value: Any, pluginID: String, key: String) throws {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        try execute("INSERT INTO plugin_data(plugin_id,key,value) VALUES(?,?,?) ON CONFLICT(plugin_id,key) DO UPDATE SET value=excluded.value", [pluginID,key,String(decoding: data, as: UTF8.self)])
    }
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do { let result = try body(); try execute("COMMIT"); return result }
        catch { try? execute("ROLLBACK"); throw error }
    }
    public func execute(_ sql: String, _ bindings: [Any] = []) throws { _ = try query(sql, bindings) }
    public func query(_ sql: String, _ bindings: [Any] = []) throws -> [[String:Any]] {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw DataToolError("数据库语句准备失败：\(String(cString: sqlite3_errmsg(handle)))") }
        defer { sqlite3_finalize(statement) }
        for (offset,value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            if let text = value as? String { sqlite3_bind_text(statement,index,text,-1,transient) }
            else if let data = value as? Data {
                if data.isEmpty { sqlite3_bind_zeroblob(statement,index,0) }
                else { _ = data.withUnsafeBytes { sqlite3_bind_blob(statement,index,$0.baseAddress,Int32(data.count),transient) } }
            } else if let integer = value as? Int64 { sqlite3_bind_int64(statement,index,integer) }
            else if let integer = value as? Int { sqlite3_bind_int64(statement,index,Int64(integer)) }
            else { sqlite3_bind_null(statement,index) }
        }
        var rows: [[String:Any]] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return rows }
            guard status == SQLITE_ROW else { throw DataToolError("数据库操作失败：\(String(cString: sqlite3_errmsg(handle)))") }
            var row: [String:Any] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let key = String(cString: sqlite3_column_name(statement,column))
                switch sqlite3_column_type(statement,column) {
                case SQLITE_INTEGER: row[key] = sqlite3_column_int64(statement,column)
                case SQLITE_TEXT: row[key] = String(cString: sqlite3_column_text(statement,column))
                case SQLITE_BLOB: row[key] = sqlite3_column_blob(statement,column).map { Data(bytes:$0,count:Int(sqlite3_column_bytes(statement,column))) } ?? Data()
                default: row[key] = NSNull()
                }
            }
            rows.append(row)
        }
    }
}
