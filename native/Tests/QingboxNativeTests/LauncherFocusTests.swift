import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherFocusTests {
    private func descendants(_ view:NSView)->[NSView]{[view]+view.subviews.flatMap{descendants($0)}}
    private func launcher()->LauncherController {
        _ = NSApplication.shared
        let controller=LauncherController()
        // 仅使用测试进程自建的透明面板，不操作用户应用或激活其他应用。
        controller.panel.alphaValue=0;controller.panel.animationBehavior = .none
        controller.showLauncher()
        return controller
    }
    private func search(_ launcher:LauncherController)throws->LauncherTextField {
        try #require(launcher.panel.contentView.flatMap{descendants($0).compactMap{$0 as? LauncherTextField}.first})
    }
    private func ready(_ launcher:LauncherController,_ field:LauncherTextField)->Bool {
        guard launcher.panel.isKeyWindow,let editor=field.currentEditor() as? NSTextView else{return false}
        return launcher.panel.firstResponder === editor && editor.isEditable && editor.isFieldEditor
    }
    private func wait(_ predicate:()->Bool) async throws -> Bool {
        for _ in 0..<100 {if predicate(){return true};try await Task.sleep(for:.milliseconds(10))}
        return predicate()
    }
    private func cleanup(_ launcher:LauncherController){launcher.hide();launcher.panel.close()}

    @Test("可见搜索页重新唤起恢复真正的文本第一响应者")
    func visibleReopen() async throws {
        let launcher=launcher();defer{cleanup(launcher)}
        let field=try search(launcher)
        #expect(field.isEditable && field.isSelectable && field.acceptsFirstResponder)
        try #require(launcher.panel.makeFirstResponder(nil))
        #expect(field.currentEditor() == nil)
        launcher.focus()
        #expect(try await wait{ready(launcher,field)})
        #expect(launcher.panel.isKeyWindow)
        #expect(field.currentEditor() is NSTextView)
    }
    @Test("唤起后的延迟焦点丢失在过渡期恢复")
    func delayedLoss() async throws {
        let launcher=launcher();defer{cleanup(launcher)}
        let field=try search(launcher)
        launcher.focus()
        // 下一主循环已经结束，再模拟AppKit后续激活处理清空fieldEditor。
        try await Task.sleep(for:.milliseconds(50))
        try #require(launcher.panel.makeFirstResponder(nil))
        #expect(field.currentEditor() == nil)
        #expect(try await wait{ready(launcher,field)})
    }
    @Test("已经正确聚焦时保留用户插入点")
    func preserveSelection() async throws {
        let launcher=launcher();defer{cleanup(launcher)}
        let field=try search(launcher)
        field.stringValue="abcdefgh";field.selectText(nil)
        let editor=try #require(field.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location:3,length:0))
        launcher.focus()
        try await Task.sleep(for:.milliseconds(750))
        #expect(ready(launcher,field))
        #expect(editor.selectedRange() == NSRange(location:3,length:0))
    }
    @Test("隐藏之后过渡期检查不重新显示或争抢焦点")
    func hiddenRecovery() async throws {
        let launcher=launcher();defer{cleanup(launcher)}
        launcher.focus();launcher.hide()
        try await Task.sleep(for:.milliseconds(750))
        #expect(!launcher.panel.isVisible)
        #expect(!launcher.panel.isKeyWindow)
    }
}
