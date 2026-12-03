import Foundation
import CryptoKit

public struct ClipboardCapture {
    public var kind: String
    public var data: Data
    public var preview: String
    public var thumbnail: Data
    public var width: Int
    public var height: Int
    public init(kind: String, data: Data, preview: String, thumbnail: Data = Data(), width: Int = 0, height: Int = 0) {
        self.kind = kind; self.data = data; self.preview = preview; self.thumbnail = thumbnail; self.width = width; self.height = height
    }
    public static func text(_ value: String) -> ClipboardCapture { .init(kind: "text", data: Data(value.utf8), preview: String(value.prefix(800))) }
    public static func files(_ paths: [String]) throws -> ClipboardCapture {
        guard !paths.isEmpty, paths.count <= 100, paths.allSatisfy({ $0.hasPrefix("/") }) else { throw DataToolError("文件记录须包含 1 至 100 个绝对路径") }
        return .init(kind: "file", data: try JSONEncoder().encode(paths), preview: paths.map { URL(fileURLWithPath:$0).lastPathComponent }.joined(separator: "、"))
    }
}
public struct ClipboardRecord {
    public let id: Int64
    public let kind: String
    public let preview: String
    public let thumbnail: Data
    public let dictionary: [String:Any]
}
public func contentHash(_ data: Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }

extension Database {
    public func recordClipboard(_ capture: ClipboardCapture, timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws {
        let bytes = capture.data.count + capture.thumbnail.count
        guard ["text","file","image"].contains(capture.kind) else { throw DataToolError("剪贴板类型不支持") }
        guard capture.kind != "text" || capture.data.count <= 1024 * 1024 else { throw DataToolError("文本超过 1 MB，未加入历史") }
        guard bytes <= 20 * 1024 * 1024 else { throw DataToolError("单条剪贴板内容超过 20 MB，未加入历史") }
        let fingerprint = contentHash(Data(capture.kind.utf8) + capture.data)
        try transaction {
            try execute("INSERT INTO clipboard_history(kind,fingerprint,data,preview,thumbnail,width,height,created_at,bytes) VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(fingerprint) DO UPDATE SET created_at=MAX(created_at,excluded.created_at)", [capture.kind,fingerprint,capture.data,capture.preview,capture.thumbnail,capture.width,capture.height,timestamp,bytes])
            let rows = try query("SELECT id,bytes FROM clipboard_history ORDER BY created_at DESC,id DESC")
            var total: Int64 = 0
            for (index,row) in rows.enumerated() {
                total += row["bytes"] as? Int64 ?? 0
                if index >= 200 || total > 128 * 1024 * 1024 { try execute("DELETE FROM clipboard_history WHERE id=?", [row["id"]!]) }
            }
        }
    }
    public func clipboardRecords(kind: String = "all") throws -> [ClipboardRecord] {
        try query("SELECT id,kind,preview,created_at,bytes,width,height,thumbnail,CASE WHEN kind='file' THEN data ELSE X'' END AS files_data FROM clipboard_history WHERE (?='all' OR kind=?) ORDER BY created_at DESC,id DESC LIMIT 200", [kind,kind]).map { row in
            let thumbnail = row["thumbnail"] as? Data ?? Data()
            var dictionary = row
            dictionary.removeValue(forKey: "files_data")
            dictionary["createdAt"] = row["created_at"]; dictionary.removeValue(forKey: "created_at")
            dictionary["thumbnail"] = thumbnail.isEmpty ? NSNull() : "data:image/png;base64," + thumbnail.base64EncodedString() as Any
            dictionary["files"] = (try? JSONDecoder().decode([String].self, from: row["files_data"] as? Data ?? Data())) ?? []
            return ClipboardRecord(id:row["id"] as! Int64,kind:row["kind"] as! String,preview:row["preview"] as! String,thumbnail:thumbnail,dictionary:dictionary)
        }
    }
    public func clipboardContent(id: Int64) throws -> (kind: String, data: Data) {
        guard let row = try query("SELECT kind,data FROM clipboard_history WHERE id=?", [id]).first else { throw DataToolError("记录已经过期，请选择其他记录") }
        return (row["kind"] as! String,row["data"] as! Data)
    }
}
