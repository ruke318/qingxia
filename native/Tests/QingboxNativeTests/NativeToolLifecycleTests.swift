import AppKit
import Foundation
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct NativeToolLifecycleTests {
    private func descendants(_ view:NSView)->[NSView]{[view]+view.subviews.flatMap{descendants($0)}}
    private func png(_ red:CGFloat)throws->Data {
        let image=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:8,bitsPerPixel:32))
        for y in 0..<2{for x in 0..<2{image.setColor(NSColor(calibratedRed:red,green:0.3,blue:0.7,alpha:1),atX:x,y:y)}}
        return try #require(image.representation(using:.png,properties:[:]))
    }
    @Test("刷新后选择另一图片清除旧卡片高亮") func imageSelectionStyle() throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),board=NSPasteboard.withUniqueName();defer{board.releaseGlobally()}
        let dataA=try png(0.1),dataB=try png(0.2),dataC=try png(0.3)
        for (index,data) in [dataA,dataB].enumerated(){try database.recordClipboard(.init(kind:"image",data:data,preview:"图片",thumbnail:data,width:2,height:2),timestamp:Int64(index+1))}
        let controller=ClipboardViewController(service:ClipboardService(database:database,pasteboard:board))
        let views=descendants(controller.view),tab=try #require(descendants(controller.view).compactMap{$0 as? ToolButton}.first{$0.title.hasPrefix("图片")})
        _ = controller.perform(NSSelectorFromString("selectCategory:"),with:tab)
        let table=try #require(views.compactMap{$0 as? NSTableView}.first)
        let oldRow=try #require(controller.tableView(table,viewFor:table.tableColumns.first,row:0))
        let oldA=try #require(descendants(oldRow).first{$0.identifier?.rawValue=="1"})
        let chooseA=NSClickGestureRecognizer();oldA.addGestureRecognizer(chooseA)
        _ = controller.perform(NSSelectorFromString("selectImage:"),with:chooseA)
        try database.recordClipboard(.init(kind:"image",data:dataC,preview:"新图片",thumbnail:dataC,width:2,height:2),timestamp:3)
        _ = controller.perform(NSSelectorFromString("reload"))
        let newRowA=try #require(controller.tableView(table,viewFor:table.tableColumns.first,row:1))
        let newA=try #require(descendants(newRowA).first{$0.identifier?.rawValue=="2"})
        let newRowB=try #require(controller.tableView(table,viewFor:table.tableColumns.first,row:0))
        let newB=try #require(descendants(newRowB).first{$0.identifier?.rawValue=="1"})
        let chooseB=NSClickGestureRecognizer();newB.addGestureRecognizer(chooseB)
        _ = controller.perform(NSSelectorFromString("selectImage:"),with:chooseB)
        #expect(newA.layer?.borderColor == ToolUI.border.cgColor)
        #expect(newB.layer?.borderColor == Theme.accent.withAlphaComponent(0.28).cgColor)
    }
    @Test("编辑后立即释放控制器保留最后草稿") func pendingDraft() throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        try database.setPluginValue("初始草稿",pluginID:"json-tools",key:"draft")
        weak var released:FormatterViewController?
        try autoreleasepool {
            let controller=FormatterViewController(database:database)
            let editor=try #require(descendants(controller.view).compactMap{$0 as? FormatterTextView}.first)
            editor.string = #"{"id":2}"#;editor.didChangeText();released=controller
        }
        #expect(released == nil)
        #expect(try database.pluginValue(pluginID:"json-tools",key:"draft") as? String == #"{"id":2}"#)
    }
}
