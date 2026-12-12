import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct HostsInteractionTests {
    enum SwitchLocation:String,CaseIterable,Sendable{case header="编辑区开关",row="列表开关"}
    private func descendants(_ root:NSView)->[NSView]{[root]+root.subviews.flatMap{descendants($0)}}
    private func fixture(enabled:Bool=false,applyStarted:DispatchSemaphore?=nil,continueApply:DispatchSemaphore?=nil) throws -> (URL,Database,URL,HostsViewController) {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),file=root.appendingPathComponent("hosts")
        let groups=[HostsGroup(id:"a",name:"分组甲",content:"10.0.0.1 a.example.test",enabled:enabled),HostsGroup(id:"b",name:"分组乙",content:"10.0.0.2 b.example.test",enabled:false)]
        try Data(HostsDocument.merge("127.0.0.1 localhost\n",groups:groups).utf8).write(to:file)
        try database.set(String(decoding:JSONEncoder().encode(groups),as:UTF8.self),for:"hosts:groups")
        let service=HostsService(database:database,systemURL:file,applyHosts:{data in
            applyStarted?.signal()
            if let continueApply,continueApply.wait(timeout:.now()+3) != .success{throw DataToolError("测试写入等待超时")}
            let request=try JSONSerialization.jsonObject(with:data) as! [String:Any]
            let before=try String(contentsOf:file,encoding:.utf8)
            guard request["expected_hash"] as? String == contentHash(Data(before.utf8)) else{throw DataToolError("测试文件版本冲突")}
            let next=try JSONDecoder().decode([HostsGroup].self,from:JSONSerialization.data(withJSONObject:request["groups"]!))
            try Data(HostsDocument.merge(before,groups:next).utf8).write(to:file,options:.atomic)
            return "测试文件已应用"
        })
        let controller=HostsViewController(service:service);_ = controller.view
        return(root,database,file,controller)
    }
    private func groups(_ database:Database)throws->[HostsGroup]{try JSONDecoder().decode([HostsGroup].self,from:Data((database.value("hosts:groups") ?? "[]").utf8))}
    private func wait(_ condition:()->Bool) async throws -> Bool {
        for _ in 0..<100{if condition(){return true};try await Task.sleep(for:.milliseconds(10))}
        return condition()
    }
    @Test("分组开关无需手动保存即可启用和停用",arguments:SwitchLocation.allCases)
    func immediateSwitch(_ location:SwitchLocation) async throws {
        let (root,database,file,controller)=try fixture();defer{try? FileManager.default.removeItem(at:root)}
        let toggle=try #require(descendants(controller.view).compactMap{$0 as? ToolToggleButton}.first{$0.action == NSSelectorFromString("toggleEnabled")})
        func change(_ value:NSControl.StateValue){
            if location == .header{toggle.state=value;_ = controller.perform(NSSelectorFromString("toggleEnabled"))}
            else{let sender=NSButton();sender.tag=0;sender.state=value;_ = controller.perform(NSSelectorFromString("toggleRow:"),with:sender)}
        }
        change(.on)
        #expect(try await wait{(try? groups(database).first?.enabled)==true})
        #expect(try String(contentsOf:file,encoding:.utf8).contains("a.example.test"))
        change(.off)
        #expect(try await wait{(try? groups(database).first?.enabled)==false})
        #expect(!(try String(contentsOf:file,encoding:.utf8)).contains("a.example.test"))
    }
    @Test("编辑内容不自动保存，按⌘S只保存当前分组")
    func commandSave() async throws {
        let (root,database,_,controller)=try fixture();defer{try? FileManager.default.removeItem(at:root)}
        let launcher=LauncherController();launcher.panel.alphaValue=0;launcher.show(controller)
        defer{launcher.hide();launcher.panel.close()}
        let views=descendants(controller.view),table=try #require(views.compactMap{$0 as? NSTableView}.first),editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable})
        table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false);editor.string="10.0.2.2 b.example.test"
        table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false);editor.string="10.0.1.1 a.example.test"
        #expect(try groups(database)[0].content == "10.0.0.1 a.example.test")
        try #require(launcher.panel.makeFirstResponder(editor))
        let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:launcher.panel.windowNumber,context:nil,characters:"s",charactersIgnoringModifiers:"s",isARepeat:false,keyCode:1))
        #expect(launcher.handle(event) == nil)
        #expect(try await wait{(try? groups(database)[0].content)=="10.0.1.1 a.example.test"})
        #expect(try groups(database)[1].content == "10.0.0.2 b.example.test")
        table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
        #expect(editor.string == "10.0.2.2 b.example.test")
    }
    @Test("开关仅保存目标分组的最新内容，保留其他未保存草稿")
    func switchSavesOnlyTarget() async throws {
        let (root,database,file,controller)=try fixture();defer{try? FileManager.default.removeItem(at:root)}
        let views=descendants(controller.view),table=try #require(views.compactMap{$0 as? NSTableView}.first),editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable})
        table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false);editor.string="10.0.2.2 b.example.test"
        table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false);editor.string="10.0.1.1 a.example.test"
        let toggle=try #require(views.compactMap{$0 as? ToolToggleButton}.first{$0.action == NSSelectorFromString("toggleEnabled")})
        toggle.state = .on;_ = controller.perform(NSSelectorFromString("toggleEnabled"))
        #expect(try await wait{(try? groups(database)[0].enabled)==true})
        #expect(try groups(database)[0].content == "10.0.1.1 a.example.test")
        #expect(try groups(database)[1].content == "10.0.0.2 b.example.test")
        #expect(try String(contentsOf:file,encoding:.utf8).contains("10.0.1.1 a.example.test"))
        table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
        #expect(editor.string == "10.0.2.2 b.example.test")
    }
    @Test("新建分组立即持久化，不等待保存文件")
    func newGroup() async throws {
        let (root,database,_,controller)=try fixture();defer{try? FileManager.default.removeItem(at:root)}
        _ = controller.perform(NSSelectorFromString("addGroup"))
        #expect(try await wait{(try? groups(database).count)==3})
    }
    @Test("删除分组先确认，确认后立即持久化")
    func removeGroup() async throws {
        let (root,database,_,controller)=try fixture();defer{try? FileManager.default.removeItem(at:root)}
        let launcher=LauncherController();launcher.panel.alphaValue=0;launcher.show(controller)
        defer{launcher.hide();launcher.panel.close()}
        _ = controller.perform(NSSelectorFromString("removeGroup"))
        #expect(try groups(database).count == 2)
        let sheet=try #require(launcher.panel.attachedSheet)
        launcher.panel.endSheet(sheet,returnCode:.alertSecondButtonReturn)
        #expect(try await wait{(try? groups(database).count)==1})
        #expect(try groups(database).first?.id == "b")
    }
    @Test("保存期间撤销回旧内容仍作为未保存草稿保留")
    func editingDuringSave() async throws {
        let started=DispatchSemaphore(value:0),proceed=DispatchSemaphore(value:0)
        let (root,database,file,controller)=try fixture(enabled:true,applyStarted:started,continueApply:proceed)
        defer{proceed.signal();try? FileManager.default.removeItem(at:root)}
        let views=descendants(controller.view),editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable}),save=try #require(views.compactMap{$0 as? ToolButton}.first{$0.title=="保存"})
        editor.string="10.0.1.1 a.example.test";_ = controller.perform(NSSelectorFromString("save"))
        try #require(try await wait{started.wait(timeout:.now()) == .success})
        editor.string="10.0.0.1 a.example.test";editor.didChangeText();proceed.signal()
        #expect(try await wait{(try? groups(database)[0].content)=="10.0.1.1 a.example.test"})
        #expect(try String(contentsOf:file,encoding:.utf8).contains("10.0.1.1 a.example.test"))
        #expect(editor.string == "10.0.0.1 a.example.test")
        #expect(save.isEnabled)
    }

    @Test("Hosts 注释纯函数：单行、多行混合、缩进保留、选区末在行首及边界光标位置")
    func commentTogglePureLogic() {
        // 1. 单行注释与取消注释（保留缩进与光标相对位置）
        let indented = "  127.0.0.1 api.test"
        let r1 = HostsViewController.toggleComment(in: indented, selectedRange: NSRange(location: 6, length: 0))
        #expect(r1.replacement == "  # 127.0.0.1 api.test")
        #expect(r1.selectedRange == NSRange(location: 8, length: 0))
        let r2 = HostsViewController.toggleComment(in: r1.replacement, selectedRange: r1.selectedRange)
        #expect(r2.replacement == indented)
        #expect(r2.selectedRange == NSRange(location: 6, length: 0))

        // 光标落在 `# ` 内部取消注释时停在缩进边界，不越界
        let rClamp = HostsViewController.toggleComment(in: "  # 127.0.0.1 api.test", selectedRange: NSRange(location: 3, length: 0))
        #expect(rClamp.replacement == "  127.0.0.1 api.test")
        #expect(rClamp.selectedRange == NSRange(location: 2, length: 0))

        // 无空格 `#127.0.0.1` 同样可取消注释
        let rNoSpace = HostsViewController.toggleComment(in: "\t#127.0.0.1 tab.test", selectedRange: NSRange(location: 5, length: 0))
        #expect(rNoSpace.replacement == "\t127.0.0.1 tab.test")
        #expect(rNoSpace.selectedRange == NSRange(location: 4, length: 0))

        // 2. 多行混合：只要存在未注释行则先全部注释，再次触发全部取消注释
        let mixed = "127.0.0.1 a.test\n# 127.0.0.2 b.test\n\n  127.0.0.3 c.test"
        let m1 = HostsViewController.toggleComment(in: mixed, selectedRange: NSRange(location: 0, length: (mixed as NSString).length))
        #expect(m1.replacement == "# 127.0.0.1 a.test\n# # 127.0.0.2 b.test\n\n  # 127.0.0.3 c.test")
        let m2 = HostsViewController.toggleComment(in: m1.replacement, selectedRange: m1.selectedRange)
        #expect(m2.replacement == mixed)

        // 3. 选区末端恰好落在下一行行首时，不多带入下一行
        let threeLines = "127.0.0.1 a\n127.0.0.2 b\n127.0.0.3 c"
        let endOfSecond = ("127.0.0.1 a\n127.0.0.2 b\n" as NSString).length
        let t1 = HostsViewController.toggleComment(in: threeLines, selectedRange: NSRange(location: 0, length: endOfSecond))
        #expect(t1.replacementRange == NSRange(location: 0, length: endOfSecond))
        #expect(t1.replacement == "# 127.0.0.1 a\n# 127.0.0.2 b\n")
        #expect(t1.selectedRange == NSRange(location: 0, length: endOfSecond + 4))

        // 4. 空行注释插入 `# ` 并将光标置于其后
        let empty = HostsViewController.toggleComment(in: "", selectedRange: NSRange(location: 0, length: 0))
        #expect(empty.replacement == "# ")
        #expect(empty.selectedRange == NSRange(location: 2, length: 0))
    }

    @Test("Hosts ⌘/ 快捷键支持注释、取消注释、撤销重做，且在只读视图/标题栏不触发，切换分组清空撤销栈")
    func commandSlashAndUndo() throws {
        let (root, _, _, controller) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.show(controller, pluginCommandID: "hosts-switch:open")

        let views = descendants(controller.view)
        let table = try #require(views.compactMap { $0 as? NSTableView }.first)
        let title = try #require(views.compactMap { $0 as? NSTextField }.first { $0.placeholderString == "分组名称" })
        let editor = try #require(views.compactMap { $0 as? NSTextView }.first { $0.isEditable })
        let save = try #require(views.compactMap { $0 as? ToolButton }.first { $0.title == "保存" })

        // 打开 Hosts 插件自动聚焦到编辑器
        #expect(launcher.panel.firstResponder === editor)
        #expect(editor.allowsUndo == true)

        // ⌘/ 注释当前行（模拟中文输入法 keyCode 44）
        let slashEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "、", charactersIgnoringModifiers: "、", isARepeat: false, keyCode: 44
        ))
        #expect(launcher.handle(slashEvent) == nil)
        #expect(editor.string == "# 10.0.0.1 a.example.test")
        #expect(save.isEnabled == true)

        // ⌘Z 撤销注释，⇧⌘Z 重做注释
        let undoEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6
        ))
        let redoEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "Z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6
        ))
        #expect(launcher.handle(undoEvent) == nil)
        #expect(editor.string == "10.0.0.1 a.example.test")
        #expect(launcher.handle(redoEvent) == nil)
        #expect(editor.string == "# 10.0.0.1 a.example.test")

        // 再次按 ⌘/ 取消注释
        let asciiSlash = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "/", charactersIgnoringModifiers: "/", isARepeat: false, keyCode: 44
        ))
        #expect(launcher.handle(asciiSlash) == nil)
        #expect(editor.string == "10.0.0.1 a.example.test")

        // 焦点在分组名称标题栏时，⌘/ 不触发编辑器注释
        try #require(launcher.panel.makeFirstResponder(title))
        #expect(launcher.handle(asciiSlash) === asciiSlash)
        #expect(editor.string == "10.0.0.1 a.example.test")

        // 切换分组后清空撤销栈，按 ⌘Z 不会撤回到上一个分组内容
        try #require(launcher.panel.makeFirstResponder(editor))
        #expect(launcher.handle(asciiSlash) == nil)
        #expect(editor.string == "# 10.0.0.1 a.example.test")
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        #expect(editor.string == "10.0.0.2 b.example.test")
        #expect(editor.undoManager?.canUndo != true)
        _ = launcher.handle(undoEvent)
        #expect(editor.string == "10.0.0.2 b.example.test")

        // 只读系统 Hosts 视图下，⌘/ 不触发修改
        _ = controller.perform(NSSelectorFromString("showSystem"))
        let systemEditor = try #require(views.compactMap { $0 as? NSTextView }.first { !$0.isEditable })
        try #require(launcher.panel.makeFirstResponder(systemEditor))
        let beforeSystem = systemEditor.string
        #expect(launcher.handle(asciiSlash) === asciiSlash)
        #expect(systemEditor.string == beforeSystem)
    }

    @Test("Hosts 编辑器粘贴、编辑、⌘/ 注释切换及撤销重做后字体与行距全程不漂移")
    func hostsFontAndLineSpacingStability() throws {
        let (root, _, _, controller) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.show(controller, pluginCommandID: "hosts-switch:open")

        let editor = try #require(descendants(controller.view).compactMap { $0 as? NSTextView }.first { $0.isEditable })
        let expectedFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let expectedSpacing: CGFloat = 12 * 0.55

        func verifyStyle() throws {
            let typingFont = try #require(editor.typingAttributes[.font] as? NSFont)
            #expect(typingFont.fontName == expectedFont.fontName)
            #expect(abs(typingFont.pointSize - 12) < 0.01)
            let typingPara = try #require(editor.typingAttributes[.paragraphStyle] as? NSParagraphStyle)
            #expect(abs(typingPara.lineSpacing - expectedSpacing) < 0.01)
            guard let storage = editor.textStorage, storage.length > 0 else { return }
            var loc = 0
            while loc < storage.length {
                var effective = NSRange()
                let attrs = storage.attributes(at: loc, effectiveRange: &effective)
                let font = try #require(attrs[.font] as? NSFont)
                #expect(font.fontName == expectedFont.fontName)
                #expect(abs(font.pointSize - 12) < 0.01)
                let para = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)
                #expect(abs(para.lineSpacing - expectedSpacing) < 0.01)
                loc = NSMaxRange(effective)
            }
        }

        try verifyStyle()

        let pasteboard = NSPasteboard.general
        let savedBoard = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let savedBoard { pasteboard.setString(savedBoard, forType: .string) }
        }
        func finishUndoTurn() { RunLoop.main.run(until: Date()) }

        // 全选粘贴
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        pasteboard.clearContents()
        pasteboard.setString("127.0.0.1 api.local\n10.0.0.9 db.local", forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        try verifyStyle()

        // ⌘/ 注释切换
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        let slashEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "/", charactersIgnoringModifiers: "/", isARepeat: false, keyCode: 44
        ))
        #expect(launcher.handle(slashEvent) == nil)
        finishUndoTurn()
        try verifyStyle()

        // ⌘Z 撤销 & ⇧⌘Z 重做
        let undoEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6
        ))
        let redoEvent = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil,
            characters: "Z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6
        ))
        #expect(launcher.handle(undoEvent) == nil)
        finishUndoTurn()
        try verifyStyle()
        #expect(launcher.handle(redoEvent) == nil)
        finishUndoTurn()
        try verifyStyle()
    }
}
