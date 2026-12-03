import Foundation
import Testing
@testable import QingboxCore

@Suite struct DataToolsTests {
    @Test func 文本去重保留字节并限制数量() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let db = try Database(url:root.appendingPathComponent("test.sqlite3"))
        for index in 0..<205 { try db.recordClipboard(.text("记录\(index)"),timestamp:Int64(index)) }
        try db.recordClipboard(.text("记录204"),timestamp:206)
        #expect(try db.clipboardRecords().count == 200)
        let first = try #require(db.clipboardRecords().first)
        #expect(try db.clipboardContent(id:first.id).data == Data("记录204".utf8))
        #expect(throws:(any Error).self) { try db.clipboardContent(id:-1) }
    }
    @Test func 插件与设置兼容旧结构且仅首次迁移备份() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let url = root.appendingPathComponent("test.sqlite3")
        do {
            let db = try Database(url:url)
            try db.set("原值",for:"theme")
            try db.setPluginValue(["键":"值"],pluginID:"demo",key:"data")
            try db.set(nil,for:"native:database-migration-v1")
        }
        let backup = url.appendingPathExtension("before-swift.bak")
        #expect(!FileManager.default.fileExists(atPath:backup.path))
        do {
            let db = try Database(url:url)
            #expect(try db.value("theme") == "原值")
            #expect((try db.pluginValue(pluginID:"demo",key:"data") as? [String:String])?["键"] == "值")
        }
        let initialBackup = try Data(contentsOf:backup)
        do { let db = try Database(url:url); try db.set("新值",for:"theme") }
        #expect(try Data(contentsOf:backup) == initialBackup)
    }
    @Test func 分组逐字节还原冲突与双栈() throws {
        let original = "# 原有\r\n127.0.0.1 localhost"
        let a = HostsGroup(id:"a",name:"测试",content:"\n10.0.0.1 a.test",enabled:true)
        let merged = try HostsDocument.merge(original,groups:[a])
        #expect(merged.hasSuffix(original))
        #expect(merged.contains("测试\n\n10.0.0.1"))
        #expect(try HostsDocument.merge(merged,groups:[]) == original)
        #expect(try HostsDocument.merge(merged,groups:[a]) == merged)
        #expect(throws:(any Error).self) { try HostsDocument.merge("10.0.0.2 A.test.\n",groups:[a]) }
        #expect(throws:Never.self) { try HostsDocument.merge("::1 a.test",groups:[a]) }
        #expect(throws:(any Error).self) { try HostsDocument.merge(HostsDocument.begin,groups:[]) }
        #expect(throws:(any Error).self) { try HostsDocument.merge("",groups:[HostsGroup(id:"b",name:"错误",content:"127.0.0.1 bad/host",enabled:true)]) }
        let crlf = "# 前\r\n\(HostsDocument.begin)\r\n10.1.1.1 old.test\r\n\(HostsDocument.end)\r\n# 后"
        #expect(try HostsDocument.merge(crlf,groups:[]) == "# 前\r\n# 后")
        #expect(HostsDocument.version(saved:"[]",system:"一") != HostsDocument.version(saved:"[]",system:"二"))
    }
    @Test func 图片原始字节缩略图与总容量分别受控() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let db = try Database(url:root.appendingPathComponent("test.sqlite3"))
        let original = Data([137,80,78,71,13,10,26,10,100,101])
        try db.recordClipboard(.init(kind:"image",data:original,preview:"原图",thumbnail:Data([1,2,3]),width:10,height:10),timestamp:0)
        let record = try #require(db.clipboardRecords().first)
        #expect(record.thumbnail == Data([1,2,3]))
        #expect(record.dictionary["data"] == nil)
        #expect(try db.clipboardContent(id:record.id).data == original)
        for index in 0..<9 { try db.recordClipboard(.init(kind:"image",data:Data(repeating:UInt8(index),count:16*1024*1024),preview:"容量"),timestamp:Int64(index+1)) }
        let row = try #require(db.query("SELECT SUM(bytes) AS total FROM clipboard_history").first)
        #expect((row["total"] as? Int64 ?? Int64.max) <= 128*1024*1024)
        #expect(throws:(any Error).self) { try db.recordClipboard(.init(kind:"image",data:Data(repeating:0,count:20*1024*1024+1),preview:"超大")) }
        #expect(throws:(any Error).self) { try ClipboardCapture.files(["相对路径"]) }
    }
    @Test func 不完整备份不能当作迁移成功() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let url = root.appendingPathComponent("test.sqlite3")
        do { let db = try Database(url:url); try db.set("原始数据",for:"keep"); try db.set(nil,for:"native:database-migration-v1") }
        let backup = url.appendingPathExtension("before-swift.bak")
        try Data().write(to:backup)
        do { _ = try Database(url:url) }
        #expect(try Data(contentsOf:backup).count > 100)
        let saved = try Database(url:backup)
        #expect(try saved.value("keep") == "原始数据")
    }

}
