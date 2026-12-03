import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct NativeDialogLifecycleTests {
    enum Destination:String,CaseIterable,Sendable {case launcher="搜索页",tool="其他工具",hidden="隐藏"}
    private func tool()->NSViewController {let controller=NSViewController();controller.view=NSView();return controller}
    private func launcher()->LauncherController {
        _ = NSApplication.shared
        let launcher=LauncherController()
        // 只验证测试自建窗体的生命周期，不显示内容，也不激活用户正在使用的应用。
        launcher.panel.alphaValue=0;launcher.panel.animationBehavior = .none
        launcher.show(tool())
        return launcher
    }
    private func sheet()->NSPanel {
        let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:120,height:60),styleMask:.titled,backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false;panel.alphaValue=0;panel.animationBehavior = .none
        return panel
    }
    private func cleanup(_ launcher:LauncherController,_ sheet:NSPanel){
        if launcher.panel.attachedSheet === sheet {launcher.panel.endSheet(sheet,returnCode:.cancel)}
        sheet.orderOut(nil);sheet.close();launcher.hide();launcher.panel.close()
    }
    private func wait(_ predicate:()->Bool) async throws -> Bool {
        for _ in 0..<100 {if predicate(){return true};try await Task.sleep(for:.milliseconds(10))}
        return predicate()
    }
    @Test("切页或隐藏会取消现有sheet并只回调一次",arguments:Destination.allCases)
    func transition(_ destination:Destination) async throws {
        let launcher=launcher(),sheet=sheet();defer{cleanup(launcher,sheet)}
        var responses:[NSApplication.ModalResponse]=[]
        launcher.panel.beginSheet(sheet){responses.append($0)}
        try #require(await wait{launcher.panel.attachedSheet === sheet})
        #expect(launcher.panel.level == .floating)
        switch destination {
        case .launcher:launcher.showLauncher()
        case .tool:launcher.show(tool())
        case .hidden:launcher.hide()
        }
        #expect(try await wait{launcher.panel.attachedSheet == nil && responses.count==1})
        #expect(responses == [.cancel])
        #expect(launcher.panel.level == .screenSaver)
        #expect(sheet.sheetParent == nil)
        #expect(!sheet.isVisible)
        launcher.hide()
        try await Task.sleep(for:.milliseconds(30))
        #expect(responses.count==1)
    }
    @Test("重新聚焦保留sheet，确认回调仍可完成")
    func focus() async throws {
        let launcher=launcher(),sheet=sheet();defer{cleanup(launcher,sheet)}
        var responses:[NSApplication.ModalResponse]=[]
        launcher.panel.beginSheet(sheet){responses.append($0)}
        try #require(await wait{launcher.panel.attachedSheet === sheet})
        launcher.focus()
        try await Task.sleep(for:.milliseconds(30))
        #expect(launcher.panel.attachedSheet === sheet)
        #expect(sheet.sheetParent === launcher.panel)
        #expect(responses.isEmpty)
        launcher.panel.endSheet(sheet,returnCode:.OK)
        #expect(try await wait{launcher.panel.attachedSheet == nil && responses.count==1})
        #expect(responses == [.OK])
    }
    @Test("系统二级弹窗保持附属关系并在退出时完整取消")
    func nestedSheets() async throws {
        let launcher=launcher(),first=sheet(),second=sheet()
        defer{if first.attachedSheet === second{first.endSheet(second,returnCode:.cancel)};second.close();cleanup(launcher,first)}
        var responses:[NSApplication.ModalResponse]=[]
        launcher.panel.beginSheet(first){responses.append($0)}
        try #require(await wait{launcher.panel.attachedSheet === first})
        first.beginSheet(second){responses.append($0)}
        try #require(await wait{first.attachedSheet === second})
        launcher.focus()
        #expect(first.attachedSheet === second)
        #expect(launcher.panel.level == .floating)
        launcher.hide()
        #expect(try await wait{responses.count==2 && first.attachedSheet==nil && launcher.panel.attachedSheet==nil})
        #expect(responses == [.cancel,.cancel])
        #expect(!first.isVisible && !second.isVisible)
        #expect(launcher.panel.level == .screenSaver)
    }

}
