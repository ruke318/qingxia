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
}
