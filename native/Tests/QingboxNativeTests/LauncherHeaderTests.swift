import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherHeaderTests {
    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }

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

    @Test("插件态展示 48pt 清爽单行整合头，且随时打字立刻切回全局搜索并保持焦点")
    func pluginHeader() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.commands = [.init(id: "json-tools:open", title: "格式化编辑器", subtitle: "格式化编辑器", kind: .command)]
        launcher.showLauncher()

        let root = try #require(launcher.panel.contentView)
        let header = try #require(descendants(root).compactMap { $0 as? LauncherHeader }.first)
        let field = try #require(descendants(root).compactMap { $0 as? LauncherTextField }.first)
        #expect(header.frame.height == LauncherController.searchHeaderHeight)
        #expect(field.font?.pointSize == 18)

        field.stringValue = "格式"
        let tool = NSViewController()
        tool.view = NSView()
        launcher.show(tool, pluginCommandID: "json-tools:open")

        // 单行插件头：48pt 高，左纯箭头返回 + 无框图标标题，中无边框安静搜索位，右纯图标全屏/设置钮
        #expect(LauncherController.pluginHeaderHeight == 48)
        #expect(header.frame.height == LauncherController.pluginHeaderHeight)
        #expect(field.isEditable)
        #expect(!field.isHiddenOrHasHiddenAncestor)
        let views = descendants(root)
        let visibleButtons = views.compactMap { $0 as? QBButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
        #expect(visibleButtons.contains { $0.symbolName == "chevron.left" && $0.title.isEmpty })
        #expect(visibleButtons.contains { $0.symbolName == "arrow.up.left.and.arrow.down.right" && $0.title.isEmpty && $0.keycapText == nil && $0.toolTip?.contains("⌘⌃F") == true })
        #expect(visibleButtons.contains { $0.symbolName == "gearshape" && $0.title.isEmpty && $0.keycapText == nil && $0.toolTip?.contains("⌘,") == true })
        let capsule = try #require(views.compactMap { $0 as? PluginBadgeCapsule }.first { !$0.isHiddenOrHasHiddenAncestor })
        #expect(capsule.titleText == "格式化编辑器")

        // 在插件态单行搜索位继续打字，立即关闭插件并切回全局搜索态，保持编辑器焦点
        var dismissed = 0
        launcher.onDismiss = { dismissed += 1 }
        field.stringValue = "hosts"
        launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        #expect(dismissed == 1)
        #expect(tool.view.superview == nil)
        #expect(header.frame.height == LauncherController.searchHeaderHeight)
        #expect(field.font?.pointSize == 18)
        #expect(field.stringValue == "hosts")
        #expect(field.currentEditor() != nil)
    }

    @Test("插件页搜索框的中文候选取消键由输入法处理")
    func markedTextEscape() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.showLauncher()
        let tool = NSViewController()
        tool.view = NSView()
        launcher.show(tool)
        let field = try #require(launcher.panel.contentView.flatMap { descendants($0).compactMap { $0 as? LauncherTextField }.first })
        try #require(launcher.panel.makeFirstResponder(field))
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.setMarkedText("拼", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(editor.hasMarkedText())
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: launcher.panel.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        #expect(launcher.handle(event) === event)
        #expect(tool.view.superview != nil)
        #expect(editor.hasMarkedText())
    }

    @Test("主搜索态、插件态及从插件态打字切回主搜索态后，搜索框文字与编辑光标均与放大镜垂直居中")
    func searchFieldVerticalCenteringAcrossTransitions() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.commands = [.init(id: "json-tools:open", title: "格式化编辑器", subtitle: "格式化编辑器", kind: .command)]
        launcher.showLauncher()

        let root = try #require(launcher.panel.contentView)
        let header = try #require(descendants(root).compactMap { $0 as? LauncherHeader }.first)
        let field = try #require(descendants(root).compactMap { $0 as? LauncherTextField }.first)
        let searchIcon = try #require(header.subviews.compactMap { $0 as? NSImageView }.first { !$0.isHidden })

        func editorMidYInHeader() throws -> CGFloat {
            let editor = try #require(field.currentEditor() as? NSTextView)
            let container: NSView = (editor.superview as? NSClipView) ?? editor
            let rectInHeader = container.convert(container.bounds, to: header)
            return rectInHeader.midY
        }

        // 1. 主搜索态（64pt 顶栏）聚焦并输入英文
        root.layoutSubtreeIfNeeded()
        #expect(abs(try editorMidYInHeader() - searchIcon.frame.midY) <= 2.0)
        field.stringValue = "wechat"
        launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        root.layoutSubtreeIfNeeded()
        #expect(abs(try editorMidYInHeader() - searchIcon.frame.midY) <= 2.0)

        // 2. 切入插件态（48pt 顶栏）并聚焦搜索位
        let tool = NSViewController()
        tool.view = NSView()
        launcher.show(tool, pluginCommandID: "json-tools:open")
        try #require(launcher.panel.makeFirstResponder(field))
        root.layoutSubtreeIfNeeded()
        let pluginIcon = try #require(descendants(header).compactMap { $0 as? NSImageView }.first {
            !$0.isHiddenOrHasHiddenAncestor && $0.frame.width == 14 && $0.frame.height == 14
        })
        let pluginIconMidY = pluginIcon.convert(pluginIcon.bounds, to: header).midY
        #expect(abs(try editorMidYInHeader() - pluginIconMidY) <= 2.0)

        // 3. 在插件态聚焦状态下直接打字切回主搜索态（此前这里会导致 field editor 滞留在 y≈6 顶边）
        field.stringValue = "wechat"
        launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        root.layoutSubtreeIfNeeded()
        #expect(header.frame.height == LauncherController.searchHeaderHeight)
        #expect(field.font?.pointSize == 18)
        let afterTransitionMidY = try editorMidYInHeader()
        #expect(abs(afterTransitionMidY - searchIcon.frame.midY) <= 2.0)
        // 验证中文输入后依然垂直居中
        field.stringValue = "微信"
        launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        root.layoutSubtreeIfNeeded()
        #expect(abs(try editorMidYInHeader() - searchIcon.frame.midY) <= 2.0)
    }
}
