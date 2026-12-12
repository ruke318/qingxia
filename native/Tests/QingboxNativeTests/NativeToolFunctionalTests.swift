import AppKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct NativeToolFunctionalTests {
    private func descendants(_ view:NSView)->[NSView]{[view]+view.subviews.flatMap{descendants($0)}}
    private func png(_ red:Int) throws -> Data {
        let image=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:8,bitsPerPixel:32))
        for y in 0..<2{for x in 0..<2{image.setColor(NSColor(calibratedRed:CGFloat(red)/255,green:0.3,blue:0.7,alpha:0.5),atX:x,y:y)}}
        return try #require(image.representation(using:.png,properties:[:]))
    }
    @Test("剪贴板刷新后仍复制用户选中的原图片") func 图片选择保持() throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),board=NSPasteboard.withUniqueName();defer{board.releaseGlobally()}
        let original=try png(40),incoming=try png(200)
        try database.recordClipboard(.init(kind:"image",data:original,preview:"已选图片",thumbnail:original,width:2,height:2),timestamp:1)
        let controller=ClipboardViewController(service:ClipboardService(database:database,pasteboard:board))
        let views=descendants(controller.view)
        let tab=try #require(views.compactMap{$0 as? ToolButton}.first{$0.title.hasPrefix("图片")})
        _ = controller.perform(NSSelectorFromString("selectCategory:"),with:tab)
        let table=try #require(views.compactMap{$0 as? NSTableView}.first)
        let row=try #require(controller.tableView(table,viewFor:table.tableColumns.first,row:0))
        let card=try #require(descendants(row).first{$0.identifier?.rawValue=="0"})
        let gesture=NSClickGestureRecognizer();card.addGestureRecognizer(gesture)
        _ = controller.perform(NSSelectorFromString("selectImage:"),with:gesture)
        try database.recordClipboard(.init(kind:"image",data:incoming,preview:"新图片",thumbnail:incoming,width:2,height:2),timestamp:2)
        _ = controller.perform(NSSelectorFromString("reload"))
        _ = controller.perform(NSSelectorFromString("copySelected"))
        #expect(board.data(forType:.png)==original)
    }
    @Test("Hosts编辑保存停用草稿并保留系统文件") func Hosts编辑保存() async throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3")),file=root.appendingPathComponent("hosts")
        try Data("127.0.0.1 localhost\n".utf8).write(to:file)
        let controller=HostsViewController(service:HostsService(database:database,systemURL:file))
        _ = controller.view
        _ = controller.perform(NSSelectorFromString("addGroup"))
        for _ in 0..<100{if try database.value("hosts:groups")?.contains("新分组")==true{break};try await Task.sleep(for:.milliseconds(10))}
        let views=descendants(controller.view)
        let title=try #require(views.compactMap{$0 as? NSTextField}.first{$0.placeholderString=="分组名称"})
        let editor=try #require(views.compactMap{$0 as? NSTextView}.first{$0.isEditable})
        title.stringValue="测试草稿";editor.string="10.1.2.3 test.example.com\n"
        _ = controller.perform(NSSelectorFromString("save"))
        for _ in 0..<100{if try database.value("hosts:groups")?.contains("测试草稿")==true{break};try await Task.sleep(for:.milliseconds(10))}
        let saved=try #require(try database.value("hosts:groups"))
        let groups=try JSONDecoder().decode([HostsGroup].self,from:Data(saved.utf8))
        #expect(groups.count==1);#expect(groups.first?.name=="测试草稿");#expect(groups.first?.content=="10.1.2.3 test.example.com\n");#expect(groups.first?.enabled==false)
        #expect(try String(contentsOf:file,encoding:.utf8)=="127.0.0.1 localhost\n")
        _ = controller.perform(NSSelectorFromString("showSystem"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && !$0.isHiddenOrHasHiddenAncestor && $0.string=="127.0.0.1 localhost\n"})
    }
    @Test("格式化输入查询校验错误，草稿关闭重开保持") func 格式化查询与草稿() async throws {
        _ = NSApplication.shared
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:root)}
        let database=try Database(url:root.appendingPathComponent("test.sqlite3"))
        let controller=FormatterViewController(database:database)
        let views=descendants(controller.view),editor=try #require(descendants(controller.view).compactMap{$0 as? FormatterTextView}.first)
        let query=try #require(views.compactMap{$0 as? FormatterQueryField}.first)
        editor.string = #""{\"id\":9223372036854775807}""#;editor.didChangeText();query.stringValue="$.id"
        _ = controller.perform(NSSelectorFromString("runQuery"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && $0.string=="9223372036854775807"})
        editor.string = #"{"id":"未闭合"#;editor.didChangeText()
        _ = controller.perform(NSSelectorFromString("runQuery"))
        #expect(views.compactMap{$0 as? NSTextView}.contains{!$0.isEditable && $0.string.contains("字符串缺少结束引号")})
        for _ in 0..<100{if try database.pluginValue(pluginID:"json-tools",key:"draft") as? String==editor.string{break};try await Task.sleep(for:.milliseconds(10))}
        let reopened=FormatterViewController(database:database)
        #expect(descendants(reopened.view).compactMap{$0 as? FormatterTextView}.first?.string==editor.string)
    }

    @Test("JSON 编辑器光标处/选区粘贴不覆盖全文，空文档/全选自动格式化，普通文本不被破坏，且支持撤销重做与空白区聚焦")
    func 格式化粘贴撤销与聚焦() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try Database(url: root.appendingPathComponent("test.sqlite3"))
        let controller = FormatterViewController(database: database)
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.show(controller, pluginCommandID: "json-tools:open")
        launcher.panel.contentView?.layoutSubtreeIfNeeded()

        let editor = try #require(descendants(controller.view).compactMap { $0 as? FormatterTextView }.first)
        let scroll = try #require(editor.enclosingScrollView as? ToolEditorScrollView)
        // 打开自动聚焦到编辑器，且空文档高度撑满可视区域，点击下方空白区也能聚焦
        #expect(launcher.panel.firstResponder === editor)
        #expect(editor.allowsUndo == true)
        #expect(editor.frame.height >= scroll.contentSize.height - 1)

        // 验证失去焦点后点击空白区域可恢复聚焦
        try #require(launcher.panel.makeFirstResponder(nil))
        let lowerPoint = scroll.convert(NSPoint(x: 40, y: 10), to: nil)
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: lowerPoint, modifierFlags: [], timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        scroll.mouseDown(with: click)
        #expect(launcher.panel.firstResponder === editor)

        let pasteboard = NSPasteboard.general
        let savedBoard = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let savedBoard { pasteboard.setString(savedBoard, forType: .string) }
        }

        // 1. 空文档粘贴 JSON 自动格式化
        func finishUndoTurn() {
            RunLoop.main.run(until: Date())
        }
        pasteboard.clearContents()
        pasteboard.setString(#"{"a":1,"b":"hello"}"#, forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        #expect(editor.string == "{\n  \"a\": 1,\n  \"b\": \"hello\"\n}")

        // 2. 光标中间粘贴不覆盖全文，仅在光标位置插入并推进光标
        let insertLocation = (editor.string as NSString).range(of: "hello").location + 5
        editor.setSelectedRange(NSRange(location: insertLocation, length: 0))
        pasteboard.clearContents()
        pasteboard.setString(" world", forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        #expect(editor.string == "{\n  \"a\": 1,\n  \"b\": \"hello world\"\n}")
        #expect(editor.selectedRange() == NSRange(location: insertLocation + 6, length: 0))

        // 3. 局部选区替换粘贴不覆盖全文
        let replaceRange = (editor.string as NSString).range(of: "world")
        editor.setSelectedRange(replaceRange)
        pasteboard.clearContents()
        pasteboard.setString("qingbox", forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        #expect(editor.string == "{\n  \"a\": 1,\n  \"b\": \"hello qingbox\"\n}")
        #expect(editor.selectedRange() == NSRange(location: replaceRange.location + 7, length: 0))

        // 4. ⌘Z / ⇧⌘Z 撤销与重做（通过非激活面板事件转发）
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
        #expect(editor.string == "{\n  \"a\": 1,\n  \"b\": \"hello world\"\n}")
        #expect(launcher.handle(redoEvent) == nil)
        finishUndoTurn()
        #expect(editor.string == "{\n  \"a\": 1,\n  \"b\": \"hello qingbox\"\n}")

        // 5. 全选覆盖粘贴普通非 JSON 文本，不被 looseJson 改写
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        pasteboard.clearContents()
        pasteboard.setString("foo:bar, baz", forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        #expect(editor.string == "foo:bar, baz")

        // 6. 全选覆盖粘贴 JSON 自动格式化，且可通过 ⌘Z 撤回
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        pasteboard.clearContents()
        pasteboard.setString(#"{"k":2}"#, forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        #expect(editor.string == "{\n  \"k\": 2\n}")
        #expect(launcher.handle(undoEvent) == nil)
        finishUndoTurn()
        #expect(editor.string == "foo:bar, baz")
    }

    private func assertMonospaceStyle(_ editor: NSTextView, expectedSize: CGFloat) throws {
        let expectedFont = NSFont.monospacedSystemFont(ofSize: expectedSize, weight: .regular)
        let expectedSpacing = expectedSize * 0.55
        let typingFont = try #require(editor.typingAttributes[.font] as? NSFont)
        #expect(typingFont.fontName == expectedFont.fontName)
        #expect(abs(typingFont.pointSize - expectedSize) < 0.01)
        let typingParagraph = try #require(editor.typingAttributes[.paragraphStyle] as? NSParagraphStyle)
        #expect(abs(typingParagraph.lineSpacing - expectedSpacing) < 0.01)

        guard let storage = editor.textStorage, storage.length > 0 else { return }
        let fullText = storage.string as NSString
        var index = 0
        while index < storage.length {
            var effective = NSRange()
            let attrs = storage.attributes(at: index, effectiveRange: &effective)
            let font = try #require(attrs[.font] as? NSFont)
            let runText = fullText.substring(with: effective)
            if runText.unicodeScalars.allSatisfy(\.isASCII) {
                #expect(font.fontName == expectedFont.fontName)
            } else {
                // CJK 字符由 AppKit 自动回退到系统中文等大字体，绝不可退化为 Helvetica 12pt
                #expect(!font.fontName.lowercased().contains("helvetica"))
            }
            #expect(abs(font.pointSize - expectedSize) < 0.01)
            let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)
            #expect(abs(paragraph.lineSpacing - expectedSpacing) < 0.01)
            index = NSMaxRange(effective)
        }
    }

    @Test("JSON 编辑器在空文档粘贴、全选粘贴、光标中间粘贴与撤销重做后字体与行距全程不退化")
    func 格式化字体行距稳定性() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try Database(url: root.appendingPathComponent("test.sqlite3"))
        let controller = FormatterViewController(database: database)
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.show(controller, pluginCommandID: "json-tools:open")

        let editor = try #require(descendants(controller.view).compactMap { $0 as? FormatterTextView }.first)
        try assertMonospaceStyle(editor, expectedSize: 14)

        let pasteboard = NSPasteboard.general
        let savedBoard = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let savedBoard { pasteboard.setString(savedBoard, forType: .string) }
        }
        func finishUndoTurn() { RunLoop.main.run(until: Date()) }

        // 1. 空文档粘贴 JSON
        pasteboard.clearContents()
        pasteboard.setString(#"{"event_code":"SCALE_HIGH_RISK_NOTIFY","enabled":true}"#, forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        try assertMonospaceStyle(editor, expectedSize: 14)

        // 2. 光标中间粘贴
        let pos = (editor.string as NSString).range(of: "NOTIFY").location + 6
        editor.setSelectedRange(NSRange(location: pos, length: 0))
        pasteboard.clearContents()
        pasteboard.setString("_V2", forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        try assertMonospaceStyle(editor, expectedSize: 14)

        // 3. 全选粘贴新 JSON
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        pasteboard.clearContents()
        pasteboard.setString(#"{"name":"高风险量表告警通知","count":42}"#, forType: .string)
        editor.paste(nil)
        finishUndoTurn()
        try assertMonospaceStyle(editor, expectedSize: 14)

        // 4. ⌘Z 撤销 & ⇧⌘Z 重做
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
        try assertMonospaceStyle(editor, expectedSize: 14)
        #expect(launcher.handle(redoEvent) == nil)
        finishUndoTurn()
        try assertMonospaceStyle(editor, expectedSize: 14)
    }

    @Test("格式化编辑器在编辑粘贴及不同窗口高度下底部查询栏、状态栏与操作按钮始终完整可见")
    func 格式化底部栏布局稳固() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try Database(url: root.appendingPathComponent("test.sqlite3"))
        let controller = FormatterViewController(database: database)
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }
        launcher.show(controller, pluginCommandID: "json-tools:open")

        let views = descendants(controller.view)
        let editor = try #require(views.compactMap { $0 as? FormatterTextView }.first)
        let query = try #require(views.compactMap { $0 as? FormatterQueryField }.first)
        let statusLabel = try #require(views.compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("JSON") })
        let actionTitles = ["格式化复制", "{}  压缩复制", "\"{}\"  压缩转义复制"]
        let buttons = actionTitles.compactMap { title in views.compactMap { $0 as? ToolButton }.first { $0.title == title } }
        try #require(buttons.count == 3)

        // 粘贴超长多行 JSON
        let bigLines = (0..<80).map { "  \"field_\($0)\": \"value_\($0)\"" }.joined(separator: ",\n")
        editor.string = "{\n\(bigLines)\n}"
        editor.didChangeText()

        for height in [CGFloat(670), CGFloat(480), CGFloat(360)] {
            launcher.resize(height: height)
            launcher.panel.contentView?.layoutSubtreeIfNeeded()
            let containerBounds = controller.view.bounds
            #expect(containerBounds.height > 200)

            for target in ([query, statusLabel] as [NSView]) + buttons {
                #expect(!target.isHiddenOrHasHiddenAncestor)
                let rectInRoot = target.convert(target.bounds, to: controller.view)
                #expect(rectInRoot.height > 0)
                #expect(rectInRoot.minY >= -1)
                #expect(rectInRoot.maxY <= containerBounds.maxY + 1)
            }
        }
    }
}
