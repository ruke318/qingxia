import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct NativeToolFunctionalTests {
    private func descendants(_ view:NSView)->[NSView]{[view]+view.subviews.flatMap{descendants($0)}}
    private func png(_ red:Int) throws -> Data {
        let image=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:8,bitsPerPixel:32))
        for y in 0..<2{for x in 0..<2{image.setColor(NSColor(calibratedRed:CGFloat(red)/255,green:0.3,blue:0.7,alpha:0.5),atX:x,y:y)}}
        return try #require(image.representation(using:.png,properties:[:]))
    }
    @Test("剪贴板刷新后仍复制用户选中的原图片") func 图片选择保持() throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),board=NSPasteboard.withUniqueName();defer{board.releaseGlobally()}
        let original=try png(40),incoming=try png(200)
        try database.recordClipboard(.init(kind:"image",data:original,preview:"已选图片",thumbnail:original,width:2,height:2),timestamp:1)
        let controller=ClipboardViewController(service:ClipboardService(database:database,pasteboard:board))
        let views=descendants(controller.view)
        let tab=try #require(views.compactMap{$0 as? ToolButton}.first{$0.title.hasPrefix("图片")})
        _ = controller.perform(NSSelectorFromString("selectCategory:"),with:tab)
        let table=try #require(views.compactMap{$0 as? NSTableView}.first)
        let row=try #require(controller.tableView(table,viewFor:table.tableColumns.first,row:0))
        let card=try #require(descendants(row).first{$0.identifier?.rawValue=="0"})
        let gesture=NSClickGestureRecognizer();card.addGestureRecognizer(gesture)
        _ = controller.perform(NSSelectorFromString("selectImage:"),with:gesture)
        try database.recordClipboard(.init(kind:"image",data:incoming,preview:"新图片",thumbnail:incoming,width:2,height:2),timestamp:2)
        _ = controller.perform(NSSelectorFromString("reload"))
        _ = controller.perform(NSSelectorFromString("copySelected"))
        #expect(board.data(forType:.png)==original)
    }
    @Test("Hosts编辑保存停用草稿并保留系统文件") func Hosts编辑保存() async throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),file=root.appendingPathComponent("hosts")
        try Data("127.0.0.1 localhost\n".utf8).write(to:file)
        let controller=HostsViewController(service:HostsService(database:database,systemURL:file))
        _ = controller.view
        _ = controller.perform(NSSelectorFromString("addGroup"))
        for _ in 0..<100{if try database.value("hosts:groups")?.contains("新分组")==true{break};try await Task.sleep(for:.milliseconds(10))}
        let views=descendants(controller.view)
        let title=try #require(views.compactMap{$0 as? NSTextField}.first{$0.placeholderString=="分组名称"})
        let editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable})
        title.stringValue="测试草稿";editor.string="10.1.2.3 test.example.com\n"
        _ = controller.perform(NSSelectorFromString("save"))
        for _ in 0..<100{if try database.value("hosts:groups")?.contains("测试草稿")==true{break};try await Task.sleep(for:.milliseconds(10))}
        let saved=try #require(try database.value("hosts:groups"))
        let groups=try JSONDecoder().decode([HostsGroup].self,from:Data(saved.utf8))
        #expect(groups.count==1);#expect(groups.first?.name=="测试草稿");#expect(groups.first?.content=="10.1.2.3 test.example.com\n");#expect(groups.first?.enabled==false)
        #expect(try String(contentsOf:file,encoding:.utf8)=="127.0.0.1 localhost\n")
        _ = controller.perform(NSSelectorFromString("showSystem"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && !$0.isHiddenOrHasHiddenAncestor && $0.string=="127.0.0.1 localhost\n"})
    }
    @Test("格式化输入查询校验错误，草稿关闭重开保持") func 格式化查询与草稿() async throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let controller=FormatterViewController(database:database)
        let views=descendants(controller.view),editor=try #require(descendants(controller.view).compactMap{$0 as? FormatterTextView}.first)
        let query=try #require(views.compactMap{$0 as? FormatterQueryField}.first)
        editor.string = #""{\"id\":9223372036854775807}""#;editor.didChangeText();query.stringValue="$.id"
        _ = controller.perform(NSSelectorFromString("runQuery"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && $0.string=="9223372036854775807"})
        editor.string = #"{"id":"未闭合"#;editor.didChangeText()
        _ = controller.perform(NSSelectorFromString("runQuery"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && $0.string.contains("字符串缺少结束引号")})
        for _ in 0..<100{if try database.pluginValue(pluginID:"json-tools",key:"draft") as? String==editor.string{break};try await Task.sleep(for:.milliseconds(10))}
        let reopened=FormatterViewController(database:database)
        #expect(descendants(reopened.view).compactMap{$0 as? FormatterTextView}.first?.string==editor.string)
    }
}
