import AppKit
import QingboxCore

@MainActor final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor private final class LauncherHeader:NSView {
    override func mouseDown(with event:NSEvent){window?.performDrag(with:event)}
}

@MainActor final class LauncherController: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let panel: LauncherPanel
    private let search=LauncherTextField(), table=NSTableView(), scroll=NSScrollView(), body=NSView(), notice=NSTextField(labelWithString:"")
    private let header=LauncherHeader(), settings=NSButton(), searchIcon=NSImageView(), contentDivider=NSView()
    private let service=SearchService(), icons=NSCache<NSString,NSImage>()
    private var results:[SearchEntry]=[], content:NSViewController?, monitor:Any?, restoreFrame:NSRect?,presentedAt:TimeInterval=0,sheetLevel:NSWindow.Level?
    private var focusGeneration:UInt64=0
    private var pluginCommandToResume: String?
    var commands:[SearchEntry]=[]
    var commandIcons:[String:NSImage]=[:]
    var onCommand:((String)->Void)?
    var onSettings:(()->Void)?
    var onDiagnostic:((String)->Void)?
    var onDismiss:(()->Void)?
    var isRecordingShortcut:(()->Bool)?
    var isFocusRecoveryBlocked:(()->Bool)?
    var fullscreenShortcut:String?="Super+Control+F"
    var isVisible:Bool { panel.isVisible }
    override init() {
        panel=LauncherPanel(contentRect:NSRect(x:0,y:0,width:900,height:60),styleMask:[.borderless,.nonactivatingPanel,.fullSizeContentView],backing:.buffered,defer:false)
        super.init()
        panel.title="轻匣";panel.isFloatingPanel=true;panel.hidesOnDeactivate=false;panel.becomesKeyOnlyIfNeeded=false
        panel.isReleasedWhenClosed=false;panel.level = .screenSaver
        panel.collectionBehavior=[.moveToActiveSpace,.canJoinAllApplications,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.delegate=self
        panel.appearance=NSAppearance(named:.aqua)
        let surface=Theme.surface(frame:NSRect(x:0,y:0,width:900,height:60))
        panel.contentView=surface.container
        surface.content.addSubview(header);surface.content.addSubview(body);surface.content.addSubview(notice);surface.content.addSubview(contentDivider)
        contentDivider.wantsLayer=true;contentDivider.layer?.backgroundColor=ToolUI.border.cgColor
        search.font = .systemFont(ofSize:18,weight:.regular);search.delegate=self
        search.isBezeled=false;search.isBordered=false;search.drawsBackground=false
        search.focusRingType = .none;search.usesSingleLineMode=true;search.textColor=Theme.ink
        search.placeholderAttributedString=NSAttributedString(string:"搜索插件、应用、文件或目录…",attributes:[.font:NSFont.systemFont(ofSize:18),.foregroundColor:Theme.secondary])
        searchIcon.image=NSImage(systemSymbolName:"magnifyingglass",accessibilityDescription:nil)
        searchIcon.symbolConfiguration=NSImage.SymbolConfiguration(pointSize:21,weight:.regular)
        searchIcon.contentTintColor=Theme.secondary;header.addSubview(searchIcon)
        header.addSubview(search)
        settings.title="⌘,";settings.font = .systemFont(ofSize:11);settings.contentTintColor=Theme.secondary;settings.wantsLayer=true;settings.layer?.cornerRadius=7;settings.layer?.borderWidth=0.7;settings.layer?.borderColor=NSColor(white:0,alpha:0.12).cgColor;settings.isBordered=false;settings.target=self;settings.action=#selector(openSettings);header.addSubview(settings)
        notice.font = .systemFont(ofSize:10);notice.textColor = Theme.secondary
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("result"));table.addTableColumn(column);table.headerView=nil;table.rowHeight=58;table.intercellSpacing = .zero
        table.delegate=self;table.dataSource=self;table.backgroundColor = .clear;table.selectionHighlightStyle = .regular
        table.target=self;table.action=#selector(openSelected)
        scroll.documentView=table;scroll.drawsBackground=false;scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true
        body.addSubview(scroll);scroll.autoresizingMask=[.width,.height]
        icons.countLimit=128
        monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self else{return event}
            return self.handle(event)
        }
        service.refreshApplications()
        layout()
    }
    func showLauncher() {
        pluginCommandToResume = nil
        focusGeneration &+= 1
        dismissSheet()
        if content != nil {onDismiss?();content=nil;body.subviews.forEach{$0.removeFromSuperview()};body.addSubview(scroll)}
        search.isEditable=true
        positionOnPointerScreen(height: 60)
        restoreFrame=nil;presentedAt=ProcessInfo.processInfo.systemUptime
        panel.initialFirstResponder=search;layout()
        NSApp.unhideWithoutActivation();panel.orderFrontRegardless();panel.makeKeyAndOrderFront(nil)
        restoreSearchFocus(selectAll:true,reason:"唤起")
        scheduleFocusRecovery();query()
    }
    func reopen() {
        if isVisible {
            focus()
        } else if let id = pluginCommandToResume,
                  commands.contains(where: { $0.id == id }), let onCommand {
            onCommand(id)
        } else {
            showLauncher()
        }
    }
    func show(_ controller:NSViewController, pluginCommandID: String? = nil) {
        focusGeneration &+= 1
        panel.initialFirstResponder=nil
        dismissSheet()
        if content != nil { onDismiss?() }
        pluginCommandToResume = pluginCommandID
        service.cancel()
        content=controller;body.subviews.forEach{$0.removeFromSuperview()};body.addSubview(controller.view)
        search.isEditable=true
        if isVisible {
            resize(height: 670)
        } else {
            restoreFrame = nil
            positionOnPointerScreen(height: 670)
            layout()
            NSApp.unhideWithoutActivation()
        }
        presentedAt=ProcessInfo.processInfo.systemUptime;panel.orderFrontRegardless();panel.makeKeyAndOrderFront(nil);panel.makeFirstResponder(controller.view)
    }
    private func positionOnPointerScreen(height: CGFloat) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let width = max(900, (screen.frame.width / 3).rounded())
        let top = screen.visibleFrame.minY + screen.visibleFrame.height * 2 / 3 + 30
        let bottom = height > 60 ? max(top - height, screen.visibleFrame.minY + 8) : top - height
        panel.setFrame(NSRect(x: screen.frame.midX - width / 2, y: bottom, width: width, height: height), display: false)
    }
    func focus(){
        focusGeneration &+= 1
        presentedAt=ProcessInfo.processInfo.systemUptime
        NSApp.unhideWithoutActivation();panel.orderFrontRegardless()
        if let sheet=panel.attachedSheet{
            var target:NSWindow=sheet
            while let child=target.attachedSheet{target=child}
            target.orderFrontRegardless();target.makeKeyAndOrderFront(nil)
        }else{
            panel.makeKeyAndOrderFront(nil)
            if content==nil{restoreSearchFocus(selectAll:false,reason:"重新聚焦")}
        }
        scheduleFocusRecovery()
    }
    private func restoreSearchFocus(selectAll:Bool,reason:String){
        guard content==nil,panel.isVisible,panel.attachedSheet==nil,sheetLevel==nil,NSApp.modalWindow==nil else{return}
        search.isEditable=true;search.isSelectable=true
        if !panel.isKeyWindow{panel.orderFrontRegardless();panel.makeKeyAndOrderFront(nil)}
        let editing=search.currentEditor().map{panel.firstResponder === $0} ?? false
        var accepted=editing
        if !editing{accepted=panel.makeFirstResponder(search)}
        if selectAll && accepted{search.selectText(nil)}
        let responder=panel.firstResponder.map{String(describing:type(of:$0))} ?? "无"
        onDiagnostic?("搜索焦点\(reason)：窗口键盘 \(panel.isKeyWindow)，文本编辑器 \(search.currentEditor() != nil)，响应者 \(responder)，恢复成功 \(accepted)")
    }
    private func scheduleFocusRecovery(){
        let generation=focusGeneration
        let recover:@MainActor @Sendable ()->Void={ [weak self] in
            guard let self,self.focusGeneration==generation,self.panel.isVisible,self.content==nil,self.panel.attachedSheet==nil,self.sheetLevel==nil,NSApp.modalWindow==nil,self.isFocusRecoveryBlocked?() != true else{return}
            if let keyWindow=NSApp.keyWindow,keyWindow !== self.panel{return}
            if self.panel.isKeyWindow,let editor=self.search.currentEditor(),self.panel.firstResponder === editor{return}
            self.restoreSearchFocus(selectAll:false,reason:"过渡期复查")
        }
        DispatchQueue.main.async(execute:recover)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6,execute:recover)
    }
    private func dismissSheet(){
        func dismiss(_ parent:NSWindow){
            guard let sheet=parent.attachedSheet else{return}
            dismiss(sheet)
            parent.endSheet(sheet,returnCode:.cancel)
        }
        dismiss(panel)
    }
    func hide() {
        focusGeneration &+= 1
        onDiagnostic?("主面板收起，附属弹窗 \(panel.attachedSheet != nil)")
        dismissSheet()
        panel.orderOut(nil);service.cancel();onDismiss?();content=nil
        body.subviews.forEach{$0.removeFromSuperview()};body.addSubview(scroll)
        results=[];table.reloadData();icons.removeAllObjects()
    }
    func showNotice(_ message:String) { if !isVisible {showLauncher()};notice.stringValue=message;resize(height:max(110,panel.frame.height)) }
    func toggleFullscreen() {
        guard content != nil else{return}
        if let restoreFrame {panel.setFrame(restoreFrame,display:true);self.restoreFrame=nil}
        else if let screen=panel.screen {restoreFrame=panel.frame;panel.setFrame(screen.visibleFrame.insetBy(dx:12,dy:12),display:true)}
        layout()
    }
    func resize(height:CGFloat) {
        var frame=panel.frame;let top=frame.maxY;frame.size.height=height;frame.origin.y=top-height
        if let screen=panel.screen {frame.origin.y=max(frame.origin.y,screen.visibleFrame.minY+8)}
        panel.setFrame(frame,display:true);layout()
    }
    private func layout() {
        let size=panel.contentView?.bounds.size ?? .zero
        let isSettings=content is SettingsController
        header.isHidden=isSettings
        contentDivider.isHidden=isSettings || content==nil
        if isSettings {
            body.frame=NSRect(origin:.zero,size:size)
            content?.view.frame=body.bounds;content?.view.autoresizingMask=[.width,.height]
            notice.frame = .zero
        } else {
            header.frame=NSRect(x:18,y:size.height-60,width:size.width-32,height:60)
            searchIcon.frame=NSRect(x:0,y:19,width:22,height:22)
            search.frame=NSRect(x:34,y:0,width:header.bounds.width-76,height:60)
            settings.frame=NSRect(x:header.bounds.width-30,y:16,width:30,height:28)
            contentDivider.frame=NSRect(x:0,y:size.height-61,width:size.width,height:1)
            notice.frame=NSRect(x:20,y:8,width:size.width-40,height:16)
            if content != nil {
                body.frame=NSRect(x:0,y:0,width:size.width,height:max(0,size.height-61))
                notice.isHidden=true
            } else {
                body.frame=NSRect(x:8,y:32,width:size.width-16,height:max(0,size.height-92))
            }
            scroll.frame=body.bounds;content?.view.frame=body.bounds;content?.view.autoresizingMask=[.width,.height]
        }
        notice.isHidden=content != nil || notice.stringValue.isEmpty
    }
    func windowWillBeginSheet(_ notification:Notification){
        focusGeneration &+= 1
        if sheetLevel==nil{sheetLevel=panel.level;panel.level = .floating}
    }
    func windowDidEndSheet(_ notification:Notification){
        if let sheetLevel{panel.level=sheetLevel;self.sheetLevel=nil}
        if panel.isVisible{focus()}
    }
    func windowDidResignKey(_ notification:Notification) {
        onDiagnostic?("主面板失去键盘焦点，应用激活 \(NSApp.isActive)，附属弹窗 \(panel.attachedSheet != nil)，其他键盘窗口 \(NSApp.keyWindow != nil)")
        DispatchQueue.main.async { [weak self] in
            guard let self,self.panel.isVisible,!self.panel.isKeyWindow,self.panel.attachedSheet==nil,self.sheetLevel==nil,NSApp.modalWindow==nil,NSApp.keyWindow==nil else{return}
            if ProcessInfo.processInfo.systemUptime-self.presentedAt<0.6{
                guard self.isFocusRecoveryBlocked?() != true else{return}
                if self.content==nil{self.restoreSearchFocus(selectAll:false,reason:"唤起过渡")}else{self.panel.makeKeyAndOrderFront(nil);self.panel.orderFrontRegardless()}
                return
            }
            guard !NSApp.isActive else{return}
            self.hide()
        }
    }
    func controlTextDidChange(_ obj:Notification) {
        guard (search.currentEditor() as? NSTextView)?.hasMarkedText() != true else{return}
        if content != nil {
            pluginCommandToResume = nil
            focusGeneration &+= 1
            onDismiss?();content=nil;body.subviews.forEach{$0.removeFromSuperview()};body.addSubview(scroll)
            panel.initialFirstResponder=search;layout();restoreSearchFocus(selectAll:false,reason:"插件页开始搜索")
        }
        query()
    }
    private func query() {
        guard content==nil else{return}
        notice.stringValue="";let text=search.stringValue
        service.search(text,commands:commands) { [weak self] items,message in
            guard let self,self.content==nil else{return}
            self.results=items;self.table.reloadData();if !items.isEmpty{self.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)}
            self.notice.stringValue=message ?? (text.isEmpty ? "" : items.isEmpty ? "没有匹配结果" : "↑ ↓ 选择   ↵ 打开   ⌘↵ 访达   Esc 隐藏")
            self.resize(height:text.isEmpty ? 60 : min(590,CGFloat(items.count)*58+92))
        }
    }
    func numberOfRows(in tableView:NSTableView)->Int {results.count}
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
        guard results.indices.contains(row) else{return nil};let item=results[row]
        let cell=NSTableCellView();let image=NSImageView(frame:NSRect(x:11,y:14,width:30,height:30));image.imageScaling = .scaleProportionallyUpOrDown
        if item.kind == .command {image.image=commandIcons[item.id] ?? PluginIcon.fallback}
        else if let icon=icons.object(forKey:item.id as NSString){image.image=icon}
        else {let icon=NSWorkspace.shared.icon(forFile:item.id);icons.setObject(icon,forKey:item.id as NSString);image.image=icon}
        let title=Theme.label(item.title,size:14,weight:.medium);title.frame=NSRect(x:53,y:30,width:700,height:20)
        let subtitle=Theme.label(item.subtitle,size:11);subtitle.textColor=Theme.secondary;subtitle.frame=NSRect(x:53,y:11,width:max(80,table.bounds.width-150),height:17)
        title.frame.size.width=max(80,table.bounds.width-150)
        title.lineBreakMode = .byTruncatingTail;subtitle.lineBreakMode = .byTruncatingMiddle
        let kind=Theme.label(item.kind == .command ? "插件":item.kind == .application ? "应用":item.kind == .directory ? "目录":"文件",size:11)
        kind.textColor=Theme.secondary;kind.alignment = .right;kind.frame=NSRect(x:table.bounds.width-86,y:21,width:72,height:16);kind.autoresizingMask=[.minXMargin]
        cell.addSubview(image);cell.addSubview(title);cell.addSubview(subtitle);cell.addSubview(kind);return cell
    }
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? {SearchResultRow()}
    @objc private func openSelected() {open(reveal:false)}
    private func open(reveal:Bool) {
        guard results.indices.contains(table.selectedRow) else{return};let item=results[table.selectedRow]
        if item.kind == .command {onCommand?(item.id);return}
        let url=URL(fileURLWithPath:item.id);hide()
        if reveal {NSWorkspace.shared.activateFileViewerSelecting([url])} else {NSWorkspace.shared.open(url)}
    }
    @objc private func goBack() {showLauncher()}
    @objc private func openSettings() {onSettings?()}
    func handle(_ event:NSEvent)->NSEvent? {
        guard panel.isKeyWindow,isRecordingShortcut?() != true else{return event}
        guard (panel.firstResponder as? NSTextView)?.hasMarkedText() != true else{return event}
        let modifiers=event.modifierFlags.intersection([.command,.control,.option,.shift])
        if modifiers == .command,let key=event.charactersIgnoringModifiers?.lowercased(){
            if key == "w" { hide(); return nil }
            // 非激活面板没有可用的应用菜单，与旧版一样直接转发编辑命令。
            let actions:[String:Selector]=["x":#selector(NSText.cut(_:)),"c":#selector(NSText.copy(_:)),"v":#selector(NSText.paste(_:)),"a":#selector(NSText.selectAll(_:))]
            if let action=actions[key],NSApp.sendAction(action,to:nil,from:nil){return nil}
            if key=="s",let hosts=content as? HostsViewController{hosts.save();return nil}
            if key=="f",content != nil,!(content is PluginHostController){let sender=NSMenuItem();sender.tag=1;if NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)),to:nil,from:sender){return nil}}
        }
        if event.keyCode==53 {if content != nil{goBack()}else{hide()};return nil}
        if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers==","{openSettings();return nil}
        if let text=Self.binding(event),let expected=fullscreenShortcut,(try? ShortcutBinding(text)) == (try? ShortcutBinding(expected)){toggleFullscreen();return nil}
        guard content==nil else{return event}
        if event.keyCode==125 || event.keyCode==126 {
            guard !results.isEmpty else{return nil};let next=max(0,min(results.count-1,table.selectedRow+(event.keyCode==125 ? 1:-1)))
            table.selectRowIndexes(IndexSet(integer:next),byExtendingSelection:false);table.scrollRowToVisible(next);return nil
        }
        if event.keyCode==36 {open(reveal:event.modifierFlags.contains(.command));return nil}
        if event.keyCode==48,results.indices.contains(table.selectedRow),results[table.selectedRow].kind == .directory {
            search.stringValue=results[table.selectedRow].id+"/";query();return nil
        }
        return event
    }
    private static func binding(_ event:NSEvent)->String? {ShortcutManager.eventText(event)}
    deinit {if let monitor{NSEvent.removeMonitor(monitor)}}
}

@MainActor private final class SearchResultRow:NSTableRowView {
    override func drawSelection(in dirtyRect:NSRect) {
        NSColor(calibratedWhite:0,alpha:0.065).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:0,dy:2),xRadius:10,yRadius:10).fill()
    }
}
