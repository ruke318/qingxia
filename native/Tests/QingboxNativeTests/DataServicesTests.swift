import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite @MainActor struct DataServicesTests {
    @Test func 隔离剪贴板保留中文隐私标记不入库() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("test.sqlite3"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let service = ClipboardService(database:database,pasteboard:board)
        board.clearContents(); board.setString(" 中文\n\t内容 ",forType:.string)
        service.capture()
        let first = try #require(database.clipboardRecords().first)
        #expect(try database.clipboardContent(id:first.id).data == Data(" 中文\n\t内容 ".utf8))
        board.clearContents(); board.setString("保密文本",forType:.string); board.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        service.capture()
        #expect(try database.clipboardRecords().count == 1)
        try service.copy(id:first.id)
        #expect(board.string(forType:.string) == " 中文\n\t内容 ")
        service.capture()
        #expect(try database.clipboardRecords().count == 1)
    }
    @Test func 原图复制使用原始PNG数据() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("test.sqlite3"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:8,bitsPerPixel:32))
        let data = try #require(bitmap.representation(using:.png,properties:[:]))
        let service = ClipboardService(database:database,pasteboard:board)
        board.clearContents(); board.setData(data,forType:.png)
        service.capture()
        let record = try #require(database.clipboardRecords().first)
        #expect(try database.clipboardContent(id:record.id).data == data)
        #expect(!record.thumbnail.isEmpty)
        try service.copy(id:record.id)
        #expect(board.data(forType:.png) == data)
    }
    @Test func Hosts版本冲突与停用分组保存不接触系统文件() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("test.sqlite3"))
        let path = root.appendingPathComponent("hosts")
        try Data("# 原有内容".utf8).write(to:path)
        let service = HostsService(database:database,systemURL:path)
        let initial = try service.snapshot()
        let group = HostsGroup(id:"a",name:"停用草稿",content:"尚未输入完成",enabled:false)
        let saved = try await service.save(groups:[group.dictionary],version:initial["version"] as! String)
        #expect((saved["groups"] as? [[String:Any]])?.count == 1)
        #expect(try String(contentsOf:path,encoding:.utf8) == "# 原有内容")
        do { _ = try await service.save(groups:[],version:initial["version"] as! String); Issue.record("旧版本不应保存成功") } catch { #expect(error.localizedDescription.contains("已发生变化")) }
        try Data("# 外部修改".utf8).write(to:path)
        #expect(try service.snapshot()["version"] as? String != saved["version"] as? String)
    }
    @Test func Hosts写入后中断按实际文件恢复而取消不提交() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("test.sqlite3"))
        let path = root.appendingPathComponent("hosts")
        let group = HostsGroup(id:"a",name:"恢复",content:"10.0.0.1 a.test",enabled:true)
        let desired = try HostsDocument.merge("# 原有",groups:[group])
        let pending: [String:Any] = ["groups":[group.dictionary],"after_hash":contentHash(Data(desired.utf8))]
        let text = String(decoding:try JSONSerialization.data(withJSONObject:pending),as:UTF8.self)
        let service = HostsService(database:database,systemURL:path)
        try Data("# 原有".utf8).write(to:path); try database.set(text,for:"hosts:pending")
        #expect((try service.snapshot()["groups"] as? [[String:Any]])?.isEmpty == true)
        #expect(try database.value("hosts:pending") == nil)
        try Data(desired.utf8).write(to:path); try database.set(text,for:"hosts:pending")
        #expect((try service.snapshot()["groups"] as? [[String:Any]])?.count == 1)
        #expect(try database.value("hosts:pending") == nil)
    }
    @Test @MainActor func 释放剪贴板服务同时停止定时器() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let db = try Database(url:root.appendingPathComponent("timer.sqlite3"))
        weak var released: ClipboardService?
        var timer: Timer?
        autoreleasepool {
            let service = ClipboardService(database:db,pasteboard:NSPasteboard.withUniqueName())
            released = service
            service.start()
            timer = Mirror(reflecting:service).children.first(where: { $0.label == "timer" })?.value as? Timer
        }
        #expect(released == nil)
        #expect(timer != nil)
        #expect(timer?.isValid == false)
    }

}
