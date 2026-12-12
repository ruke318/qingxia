import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct PluginIconTests {
    private func descendants(_ root:NSView)->[NSView]{[root]+root.subviews.flatMap{descendants($0)}}
    private func bitmap(_ image:NSImage) throws -> NSBitmapImageRep {
        let result = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:64,pixelsHigh:64,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
        let context = try #require(NSGraphicsContext(bitmapImageRep:result))
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=context
        image.draw(in:NSRect(x:0,y:0,width:64,height:64))
        NSGraphicsContext.restoreGraphicsState()
        return result
    }
    @Test("插件管理显示格式化编辑器的紫罗兰柔底彩色圆角图标") func 内置插件管理图标() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let manager=ShortcutManager(database:try Database(url:root.appendingPathComponent("test.sqlite3")))
        let controller=SettingsController(manager:manager,shortcuts:[],plugins:[PluginSettingsRow(id:"json-tools",name:"格式化编辑器",version:"1.0",builtin:true,enabled:true)],selectedTab:1)
        let image=try #require(descendants(controller.view).compactMap{$0 as? NSImageView}.first?.image)
        let color=try #require(bitmap(image).colorAt(x:8,y:32)?.usingColorSpace(.sRGB))
        #expect(color.alphaComponent > 0.10)
        #expect(color.blueComponent > color.greenComponent)
        #expect(image.tiffRepresentation != PluginIcon.fallback.tiffRepresentation)
    }
    @Test("命令沿用插件清单中的 SVG 和 PNG 图标", arguments:["svg","png"]) func 清单图标(format:String) throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let directory=root.appendingPathComponent("plugins/probe")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try Data("<html></html>".utf8).write(to:directory.appendingPathComponent("index.html"))
        try Data("{\"id\":\"probe\",\"name\":\"测试插件\",\"version\":\"1\",\"apiVersion\":1,\"entry\":\"index.html\",\"icon\":\"icon.\(format)\",\"commands\":[{\"id\":\"open\",\"title\":\"打开\",\"keywords\":[]}],\"permissions\":[]}".utf8).write(to:directory.appendingPathComponent("manifest.json"))
        let svg=Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="#ff0000"/></svg>"##.utf8)
        let bytes:Data
        if format=="png"{let source=try #require(NSImage(data:svg));bytes=try #require(bitmap(source).representation(using:.png,properties:[:]))}else{bytes=svg}
        try bytes.write(to:directory.appendingPathComponent("icon.\(format)"))
        let catalog=PluginCatalog(database:database,localDirectory:root.appendingPathComponent("plugins"),bundledDirectory:root.appendingPathComponent("空"))
        try catalog.reload()
        let image=catalog.icon(for:"probe:open")
        let color=try #require(bitmap(image).colorAt(x:32,y:32)?.usingColorSpace(.deviceRGB))
        #expect(color.redComponent>0.98 && color.greenComponent<0.02 && color.blueComponent<0.02 && color.alphaComponent>0.98)
        #expect(catalog.icon(for:"probe") === image)
        let manager=ShortcutManager(database:database)
        let controller=SettingsController(manager:manager,shortcuts:[],plugins:[PluginSettingsRow(id:"probe",name:"测试插件",version:"1",builtin:false,enabled:true)],pluginIcons:["probe":image],selectedTab:1)
        #expect(descendants(controller.view).compactMap{$0 as? NSImageView}.first?.image === image)
        try Data("无效图片".utf8).write(to:directory.appendingPathComponent("icon.\(format)"))
        try catalog.reload()
        #expect(catalog.icon(for:"probe") !== image)
    }
    @Test("图标读取时重新拒绝已被替换为越界链接的资源") func 图标链接不能逃逸() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let directory=root.appendingPathComponent("plugins/probe")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try Data("<html></html>".utf8).write(to:directory.appendingPathComponent("index.html"))
        try Data(#"{"id":"probe","name":"测试插件","version":"1","apiVersion":1,"entry":"index.html","icon":"icon.svg","commands":[{"id":"open","title":"打开","keywords":[]}],"permissions":[]}"#.utf8).write(to:directory.appendingPathComponent("manifest.json"))
        let svg=Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="#ff0000"/></svg>"##.utf8)
        let icon=directory.appendingPathComponent("icon.svg"),outside=root.appendingPathComponent("外部.svg")
        try svg.write(to:icon);try svg.write(to:outside)
        let catalog=PluginCatalog(database:database,localDirectory:root.appendingPathComponent("plugins"),bundledDirectory:root.appendingPathComponent("空"))
        try catalog.reload()
        try FileManager.default.removeItem(at:icon)
        try FileManager.default.createSymbolicLink(at:icon,withDestinationURL:outside)
        let image=catalog.icon(for:"probe")
        let color=try #require(bitmap(image).colorAt(x:32,y:32))
        #expect(color.alphaComponent<0.1)
    }
    @Test("全部内置命令与插件均使用专属低饱和彩色柔底圆角图标，彻底消灭灰拼图") func 全套彩色柔底图标() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let catalog=PluginCatalog(database:database,localDirectory:root.appendingPathComponent("空"),bundledDirectory:root.appendingPathComponent("空"))
        try catalog.reload()
        let fallbackData = PluginIcon.fallback.tiffRepresentation
        let expectedIDs = [
            "screenshot", "recording", "long-capture",
            "clipboard-history", "hosts-switch", "json-tools",
            "crypto-tools", "qr-tools", "timestamp-tools", "settings"
        ]
        for id in expectedIDs {
            let icon = catalog.icon(for: id)
            #expect(icon.size == NSSize(width: 28, height: 28))
            #expect(icon.tiffRepresentation != fallbackData)
            let rep = try bitmap(icon)
            // 圆角背景非透明
            let bgSample = try #require(rep.colorAt(x: 10, y: 10))
            #expect(bgSample.alphaComponent > 0.10)
            // 同时验证 22×22 插件头小图标规格
            let compact = try #require(PluginIcon.builtin(id, size: 22, cornerRadius: 5.5))
            #expect(compact.size == NSSize(width: 22, height: 22))
        }
        #expect(catalog.icon(for: "screenshot").tiffRepresentation != catalog.icon(for: "recording").tiffRepresentation)
        #expect(catalog.icon(for: "json-tools:open") === catalog.icon(for: "json-tools"))
    }
}
