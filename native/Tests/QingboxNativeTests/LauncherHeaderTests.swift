import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherHeaderTests {
    private func descendants(_ view:NSView)->[NSView]{[view]+view.subviews.flatMap{descendants($0)}}

    @Test("⌘W 收起插件窗口并释放当前内容")
    func closePluginWindow() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        let plugin = NSViewController()
        plugin.view = NSView()
        launcher.show(plugin)
        try #require(launcher.panel.isKeyWindow)

        let close = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: .command, timestamp: 0, windowNumber: launcher.panel.windowNumber,
            context: nil, characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13))
        #expect(launcher.handle(close) == nil)
        #expect(!launcher.isVisible)
        #expect(plugin.view.superview == nil)
    }

    @Test("收起后重新唤出恢复原插件命令，返回搜索后停止恢复")
    func resumePluginAfterHiding() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        let id = "test-plugin:second-command"
        launcher.commands = [.init(id: id, title: "测试插件命令", subtitle: "测试插件", kind: .command)]
        var opened: [String] = []
        func showPlugin(_ id: String) {
            let plugin = NSViewController()
            plugin.view = NSView()
            launcher.show(plugin, pluginCommandID: id)
        }
        launcher.onCommand = { command in opened.append(command); showPlugin(command) }
        defer { launcher.onCommand = nil }
        showPlugin(id)
        launcher.hide()

        launcher.reopen()
        #expect(opened == [id])
        #expect(launcher.isVisible)
        launcher.hide()
        launcher.reopen()
        #expect(opened == [id, id])
        launcher.showLauncher()
        launcher.hide()
        launcher.reopen()
        #expect(opened == [id, id])

        showPlugin(id)
        launcher.hide()
        launcher.commands = []
        launcher.reopen()
        #expect(opened == [id, id])
        #expect(launcher.isVisible)
    }

    @Test("进入插件仍保留旧版搜索图标、搜索词和可编辑输入栏")
    func pluginHeader() throws {
        _ = NSApplication.shared
        let launcher=LauncherController();launcher.panel.alphaValue=0
        defer{launcher.hide();launcher.panel.close()}
        launcher.showLauncher()
        let field=try #require(launcher.panel.contentView.flatMap{descendants($0).compactMap{$0 as? LauncherTextField}.first})
        field.stringValue="格式"
        let tool=NSViewController();tool.view=NSView()
        launcher.show(tool)
        #expect(field.stringValue == "格式")
        #expect(field.isEditable)
        #expect(field.font?.pointSize == 18)
        let views=descendants(try #require(launcher.panel.contentView))
        #expect(views.compactMap{$0 as? NSImageView}.contains{!$0.isHiddenOrHasHiddenAncestor})
        #expect(!views.compactMap{$0 as? NSButton}.contains{$0.title == "‹" && !$0.isHiddenOrHasHiddenAncestor})
        var dismissed=0;launcher.onDismiss={dismissed+=1}
        field.stringValue="hosts"
        launcher.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:field))
        #expect(dismissed == 1)
        #expect(tool.view.superview == nil)
        #expect(field.stringValue == "hosts")
        #expect(field.currentEditor() != nil)
    }
    @Test("插件页搜索框的中文候选取消键由输入法处理")
    func markedTextEscape() throws {
        _ = NSApplication.shared
        let launcher=LauncherController();launcher.panel.alphaValue=0
        defer{launcher.hide();launcher.panel.close()}
        launcher.showLauncher()
        let tool=NSViewController();tool.view=NSView();launcher.show(tool)
        let field=try #require(launcher.panel.contentView.flatMap{descendants($0).compactMap{$0 as? LauncherTextField}.first})
        try #require(launcher.panel.makeFirstResponder(field))
        let editor=try #require(field.currentEditor() as? NSTextView)
        editor.setMarkedText("拼",selectedRange:NSRange(location:1,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
        try #require(editor.hasMarkedText())
        let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:launcher.panel.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53))
        #expect(launcher.handle(event) === event)
        #expect(tool.view.superview != nil)
        #expect(editor.hasMarkedText())
    }
}
