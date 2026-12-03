import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct SettingsLayoutTests {
    private func descendants(_ root:NSView)->[NSView]{[root]+root.subviews.flatMap{descendants($0)}}
    @Test("设置沿用旧版侧栏并在原位录入快捷键") func 旧版设置布局() throws {
        _ = NSApplication.shared
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let manager=ShortcutManager(database:try Database(url:directory.appendingPathComponent("test.sqlite3")))
        manager.values=["launcher":"Alt+Space","fullscreen":"Control+F","screenshot":"Super+Shift+X","recording":"Super+Shift+R"]
        let controller=SettingsController(manager:manager,shortcuts:[
            ShortcutSettingsRow(id:"launcher",title:"唤起轻匣",group:"轻匣"),
            ShortcutSettingsRow(id:"screenshot",title:"截图",group:"轻匣",suggestion:"Alt+Shift+A"),
            ShortcutSettingsRow(id:"recording",title:"录屏",group:"轻匣"),
            ShortcutSettingsRow(id:"fullscreen",title:"插件全屏",group:"轻匣"),
            ShortcutSettingsRow(id:"crypto:encode",title:"编码",group:"编码工具"),
            ShortcutSettingsRow(id:"crypto:hash",title:"哈希",group:"编码工具")
        ],plugins:[PluginSettingsRow(id:"clipboard",name:"剪贴板",version:"1.0",builtin:true,enabled:true),PluginSettingsRow(id:"crypto",name:"编码工具",version:"1.0",builtin:false,enabled:true)])
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:670),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;controller.view.wantsLayer=true;controller.view.layer?.backgroundColor=NSColor(white:0.98,alpha:1).cgColor;window.contentView=controller.view;controller.view.layoutSubtreeIfNeeded()
        defer{window.contentView=nil;window.close();manager.stop()}
        var views=descendants(controller.view)
        let scroll=try #require(views.compactMap{$0 as? NSScrollView}.first)
        #expect(scroll.frame.minX==204);#expect(!scroll.hasVerticalScroller)
        let recorder=try #require(views.compactMap{$0 as? ShortcutRecorder}.first)
        #expect(recorder.frame.width==104);#expect(recorder.frame.height==30)
        for field in views.compactMap({$0 as? ShortcutRecorder}){#expect(abs(field.convert(field.bounds,to:controller.view).maxX-868)<1)}
        #expect(views.compactMap{$0 as? NSTextField}.contains{$0.stringValue=="常用操作"})
        let bitmap=try #require(controller.view.bitmapImageRepForCachingDisplay(in:controller.view.bounds));controller.view.cacheDisplay(in:controller.view.bounds,to:bitmap)
        try #require(bitmap.representation(using:.png,properties:[:])).write(to:URL(fileURLWithPath:"/tmp/qingbox-settings-native.png"))
        let plugins=try #require(views.compactMap{$0 as? NSButton}.first{$0.title=="插件"})
        _ = controller.perform(NSSelectorFromString("changeTab:"),with:plugins);controller.view.layoutSubtreeIfNeeded()
        views=descendants(controller.view)
        #expect(views.compactMap{$0 as? NSTextField}.contains{$0.stringValue=="内置插件"})
        #expect(views.compactMap{$0 as? NSTextField}.contains{$0.stringValue=="本地插件"})
        let pluginBitmap=try #require(controller.view.bitmapImageRepForCachingDisplay(in:controller.view.bounds));controller.view.cacheDisplay(in:controller.view.bounds,to:pluginBitmap)
        try #require(pluginBitmap.representation(using:.png,properties:[:])).write(to:URL(fileURLWithPath:"/tmp/qingbox-settings-plugins-native.png"))
    }
}
