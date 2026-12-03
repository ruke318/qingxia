import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct ToolLayoutTests {
    private func descendants(_ root:NSView) -> [NSView] { [root]+root.subviews.flatMap {descendants($0)} }
    private func render(_ controller:NSViewController,name:String) throws -> [NSView] {
        _ = NSApplication.shared
        let root=controller.view;root.wantsLayer=true;root.layer?.backgroundColor=NSColor(calibratedWhite:0.98,alpha:1).cgColor;root.frame=NSRect(x:0,y:0,width:780,height:550)
        let window=NSWindow(contentRect:root.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=root;window.backgroundColor=NSColor(calibratedWhite:0.98,alpha:1);root.layoutSubtreeIfNeeded()
        let bitmap=try #require(root.bitmapImageRepForCachingDisplay(in:root.bounds));root.cacheDisplay(in:root.bounds,to:bitmap)
        let data=try #require(bitmap.representation(using:.png,properties:[:]));try data.write(to:URL(fileURLWithPath:"/tmp/qingbox-\(name).png"))
        let views=descendants(root)
        for scroll in views.compactMap({$0 as? NSScrollView}).filter({!$0.isHiddenOrHasHiddenAncestor}) {#expect(scroll.frame.width > 80);#expect(scroll.frame.height > 30);#expect(!scroll.drawsBackground)}
        window.contentView=nil
        return views
    }
    @Test("原生工具保持旧版尺寸与透明编辑区") func 工具布局() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer {try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let hosts=root.appendingPathComponent("hosts");try Data("127.0.0.1 localhost\n".utf8).write(to:hosts)
        let group=HostsGroup(id:"test",name:"开发环境",content:"# 本地服务\n127.0.0.1 api.example.com",enabled:false)
        try database.set(String(decoding:JSONEncoder().encode([group]),as:UTF8.self),for:"hosts:groups")
        let hostViews=try render(HostsViewController(service:HostsService(database:database,systemURL:hosts)),name:"hosts-native")
        #expect(hostViews.compactMap {$0 as? NSTableView}.first?.enclosingScrollView?.frame.width == 180)
        try database.recordClipboard(.text("中文文本记录\n第二行内容"))
        let clipboard=ClipboardViewController(service:ClipboardService(database:database,pasteboard:NSPasteboard.withUniqueName()))
        let clipboardViews=try render(clipboard,name:"clipboard-native")
        #expect(clipboardViews.compactMap {$0 as? ToolButton}.contains {$0.title == "文本  1"})

        let bitmap=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:10,pixelsHigh:10,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:40,bitsPerPixel:32))
        let thumbnail=try #require(bitmap.representation(using:.png,properties:[:]))
        for index in 0..<3 {try database.recordClipboard(.init(kind:"image",data:Data("图片\(index)".utf8),preview:"图片",thumbnail:thumbnail,width:10,height:10))}
        let imageTab=try #require(clipboardViews.compactMap {$0 as? ToolButton}.first {$0.tag == 2 && $0.title.hasPrefix("图片")});_ = clipboard.perform(NSSelectorFromString("selectCategory:"),with:imageTab)
        let imageViews=try render(clipboard,name:"clipboard-images-native")
        let imageTable=try #require(imageViews.compactMap {$0 as? NSTableView}.first);#expect(imageTable.numberOfRows == 2)
        try database.setPluginValue("{\n  \"id\": 9223372036854775807,\n  \"name\": \"轻匣\"\n}",pluginID:"json-tools",key:"draft")
        let formatter=FormatterViewController(database:database)
        let formatterViews=try render(formatter,name:"formatter-native")
        #expect(formatterViews.contains {$0 is EditorGutterView})
        let actionTitles=formatterViews.compactMap {$0 as? ToolButton}.map(\.title)
        #expect(actionTitles.contains("格式化复制"));#expect(!actionTitles.contains("格式化"));#expect(!actionTitles.contains("JSON"));#expect(!actionTitles.contains("粘贴"))
        let nativeEditor=try #require(formatterViews.compactMap {$0 as? FormatterTextView}.first)
        #expect(nativeEditor.normalizePaste?("{\"id\":9223372036854775807}") == "{\n  \"id\": 9223372036854775807\n}")
        let query=try #require(formatterViews.compactMap {$0 as? FormatterQueryField}.first);query.stringValue="$.id";_ = formatter.perform(NSSelectorFromString("runQuery"))
        #expect(try database.pluginValue(pluginID:"json-tools",key:"queryHistory") as? [String] == ["$.id"])
        #expect(formatterViews.compactMap {$0 as? NSTextView}.contains {$0.string.contains("9223372036854775807") && !$0.isEditable})
        _ = try render(formatter,name:"formatter-query-native")
        nativeEditor.string="<section><h1>轻匣</h1><p>原生编辑器</p></section>";nativeEditor.didChangeText()
        #expect(query.isHiddenOrHasHiddenAncestor)
        _ = try render(formatter,name:"formatter-markup-native")
    }
}
