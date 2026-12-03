import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct HostsFeedbackTests {
    private func descendants(_ root:NSView)->[NSView]{[root]+root.subviews.flatMap{descendants($0)}}
    @Test("Hosts冲突失败必须弹窗、恢复开关并保留未保存内容")
    func conflictFeedback() async throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),system=root.appendingPathComponent("hosts")
        let groups=[HostsGroup(id:"test",name:"测试环境",content:"10.0.0.1 app.example.com",enabled:true),HostsGroup(id:"production",name:"生产",content:"10.0.0.2 app.example.com",enabled:false)]
        let saved=String(decoding:try JSONEncoder().encode(groups),as:UTF8.self)
        try database.set(saved,for:"hosts:groups")
        let original=try HostsDocument.merge("127.0.0.1 localhost\n",groups:groups)
        try Data(original.utf8).write(to:system)
        let controller=HostsViewController(service:HostsService(database:database,systemURL:system))
        let launcher=LauncherController();launcher.panel.alphaValue=0;launcher.panel.animationBehavior = .none
        defer{launcher.hide();launcher.panel.close()}
        launcher.show(controller)
        let views=descendants(controller.view)
        let table=try #require(views.compactMap{$0 as? NSTableView}.first)
        table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
        let toggle=try #require(views.compactMap{$0 as? ToolToggleButton}.first{$0.action == NSSelectorFromString("toggleEnabled")})
        let editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable})
        let footer=try #require(views.compactMap{$0 as? NSTextField}.first{$0.stringValue == "分组与系统内容一致"})
        editor.string="# 未保存的修订\n10.0.0.2 app.example.com"
        toggle.state = .on;_ = controller.perform(NSSelectorFromString("toggleEnabled"))
        for _ in 0..<100{if footer.stringValue.contains("未切换"){break};try await Task.sleep(for:.milliseconds(10))}
        #expect(footer.stringValue.contains("未切换"))
        #expect(toggle.state == .off)
        #expect(editor.string == "# 未保存的修订\n10.0.0.2 app.example.com")
        #expect(try database.value("hosts:groups") == saved)
        #expect(try String(contentsOf:system,encoding:.utf8) == original)
        #expect(footer.textColor != Theme.secondary)
        #expect(footer.font?.pointSize ?? 0 >= 11)
        let sheet=try #require(launcher.panel.attachedSheet)
        let messages=descendants(try #require(sheet.contentView)).compactMap{$0 as? NSTextField}.map(\.stringValue).joined(separator:"\n")
        #expect(messages.contains("Hosts 切换失败"))
        #expect(messages.contains("app.example.com") && messages.contains("测试环境") && messages.contains("生产"))
        #expect(!messages.contains("app.example.com:2"))
    }
}
