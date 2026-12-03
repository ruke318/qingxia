import AppKit
import QingboxCore

struct ShortcutSettingsRow {let id:String;let title:String;let group:String;var suggestion:String?=nil;var enabled:Bool=true}
struct PluginSettingsRow {let id:String;let name:String;let version:String;let builtin:Bool;let enabled:Bool;var error:String?=nil}

@MainActor final class ShortcutRecorder: NSButton {
    var id="",value:String?, onSave:((String?)->Void)?,onRecording:((Bool)->Void)?
    private var listening=false,monitor:Any?
    override var acceptsFirstResponder:Bool {true}
    init(id:String,value:String?) {
        self.id=id;self.value=value;super.init(frame:.zero)
        bezelStyle = .rounded;target=self;action=#selector(begin);refresh()
    }
    required init?(coder:NSCoder){fatalError("不支持从归档加载")}
    private func refresh(){title=value.flatMap{try? ShortcutBinding($0).display} ?? "未设置";needsDisplay=true}
    override func draw(_ dirtyRect:NSRect){
        NSColor(white:1,alpha:0.55).setFill();let frame=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:8,yRadius:8);frame.fill();NSColor(white:0,alpha:0.12).setStroke();frame.lineWidth=0.7;frame.stroke()
        let font=NSFont.systemFont(ofSize:12)
        if listening || value==nil{let text=title as NSString;let attributes:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:Theme.secondary];let size=text.size(withAttributes:attributes);text.draw(at:NSPoint(x:(bounds.width-size.width)/2,y:(bounds.height-size.height)/2),withAttributes:attributes);return}
        let parts=title.split(separator:" ").map(String.init)
        let widths=parts.map{($0 as NSString).size(withAttributes:[.font:font]).width+12}
        var x=(bounds.width-widths.reduce(0,+)-CGFloat(max(0,parts.count-1))*4)/2
        for (index,part) in parts.enumerated(){let rect=NSRect(x:x,y:4,width:widths[index],height:22);NSColor(white:1,alpha:0.8).setFill();let key=NSBezierPath(roundedRect:rect,xRadius:4,yRadius:4);key.fill();NSColor(white:0,alpha:0.13).setStroke();key.lineWidth=0.6;key.stroke();let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:Theme.ink];let size=(part as NSString).size(withAttributes:attrs);part.draw(at:NSPoint(x:rect.midX-size.width/2,y:rect.midY-size.height/2),withAttributes:attrs);x+=widths[index]+4}
    }
    @objc private func begin(){
        guard !listening else{return}
        listening=true;title="按下组合键";needsDisplay=true;onRecording?(true);window?.makeFirstResponder(self)
        monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] event in
            guard let self,self.listening,self.window?.isKeyWindow==true else{return event};self.keyDown(with:event);return nil
        }
    }
    func record(_ value:String){guard listening else{return};finish(value,save:true)}
    override func keyDown(with event:NSEvent) {
        guard listening else {super.keyDown(with:event);return}
        if event.keyCode==53 {finish(nil,save:false);return}
        if event.keyCode==51 || event.keyCode==117 {finish(nil,save:true);return}
        if let value=ShortcutManager.eventText(event){finish(value,save:true)}
    }
    private func finish(_ next:String?,save:Bool){listening=false;if let monitor{NSEvent.removeMonitor(monitor);self.monitor=nil};onRecording?(false);if save{onSave?(next)};refresh()}
    override func resignFirstResponder()->Bool {if listening{finish(nil,save:false)};return super.resignFirstResponder()}
    deinit{if let monitor{NSEvent.removeMonitor(monitor)}}
}

@MainActor private final class SettingsCanvas:NSView {
    var onLayout:(()->Void)?
    override var isFlipped:Bool {true}
    override func layout(){super.layout();onLayout?()}
}
@MainActor private final class SidebarSurface:NSView {
    override var isFlipped:Bool {true}
    override func draw(_ dirtyRect:NSRect){
        NSColor(calibratedWhite:0,alpha:0.025).setFill();bounds.fill()
        NSColor(calibratedWhite:0,alpha:0.09).setFill();NSRect(x:bounds.maxX-0.5,y:0,width:0.5,height:bounds.height).fill()
    }
}
@MainActor private final class NavigationButton:NSButton {
    var selected=false{didSet{needsDisplay=true}}
    override func draw(_ dirtyRect:NSRect){
        if selected{NSColor(calibratedWhite:0,alpha:0.075).setFill();NSBezierPath(roundedRect:bounds,xRadius:8,yRadius:8).fill()}
        let attributes:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:12,weight:.medium),.foregroundColor:Theme.ink]
        title.draw(at:NSPoint(x:40,y:(bounds.height-16)/2),withAttributes:attributes)
        if let image{image.withSymbolConfiguration(.init(pointSize:18,weight:.regular))?.draw(in:NSRect(x:12,y:9,width:18,height:18))}
    }
}
@MainActor private final class SettingsLine:NSView {
    override func draw(_ dirtyRect:NSRect){NSColor(calibratedWhite:0,alpha:0.08).setFill();NSRect(x:0,y:0,width:bounds.width,height:0.5).fill()}
}

@MainActor final class SettingsController:NSViewController {
    let manager:ShortcutManager
    var shortcutRows:[ShortcutSettingsRow]
    var pluginRows:[PluginSettingsRow]
    var pluginIcons:[String:NSImage]
    var onImport:((URL)throws->Void)?,onEnable:((String,Bool)throws->Void)?,onRemove:((String)throws->Void)?
    var onReload:(()->Void)?,onBack:(()->Void)?
    private let sidebar=SidebarSurface(),scroll=NSScrollView(),status=NSTextField(labelWithString:"")
    private let heading=Theme.label("快捷键",size:20,weight:.semibold)
    private let detail=Theme.label("点击组合键修改，退格清除，Esc 取消",size:12)
    private let document=SettingsCanvas()
    private var rows=NSStackView(),buttons:[NavigationButton]=[],tab=0
    private var collapsedGroups=Set<String>()
    private let back=NSButton(title:"‹  返回轻匣",target:nil,action:nil)
    private let importButton=NSButton(title:"导入本地插件",target:nil,action:nil)
    var selectedTab:Int{tab}
    init(manager:ShortcutManager,shortcuts:[ShortcutSettingsRow],plugins:[PluginSettingsRow],pluginIcons:[String:NSImage]=[:],selectedTab:Int=0){self.manager=manager;shortcutRows=shortcuts;pluginRows=plugins;self.pluginIcons=pluginIcons;tab=selectedTab;super.init(nibName:nil,bundle:nil)}
    required init?(coder:NSCoder){fatalError("不支持从归档加载")}
    override func loadView(){
        let canvas=SettingsCanvas(frame:NSRect(x:0,y:0,width:900,height:670));view=canvas
        canvas.onLayout={ [weak self] in self?.layoutContent() }
        view.addSubview(sidebar);view.addSubview(heading);view.addSubview(detail);view.addSubview(scroll);view.addSubview(status);view.addSubview(importButton)
        back.isBordered=false;back.alignment = .left;back.font = .systemFont(ofSize:11);back.contentTintColor=Theme.secondary;back.target=self;back.action=#selector(goBack);sidebar.addSubview(back)
        let caption=Theme.label("设置",size:11);caption.textColor=Theme.secondary;caption.frame=NSRect(x:24,y:80,width:120,height:16);sidebar.addSubview(caption)
        for (index,title,symbol) in [(0,"快捷键","command"),(1,"插件","square.grid.2x2")]{
            let button=NavigationButton(title:title,target:self,action:#selector(changeTab(_:)));button.tag=index;button.isBordered=false;button.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil);sidebar.addSubview(button);buttons.append(button)
        }
        detail.textColor=Theme.secondary;status.textColor = .systemRed;status.font = .systemFont(ofSize:11)
        importButton.target=self;importButton.action=#selector(importPlugin);importButton.bezelStyle = .rounded;importButton.font = .systemFont(ofSize:12)
        scroll.drawsBackground=false;scroll.hasVerticalScroller=false;scroll.autohidesScrollers=true;scroll.scrollerStyle = .overlay;scroll.documentView=document
        render();layoutContent()
    }
    private func layoutContent(){
        let size=view.bounds.size
        guard size.width>236,size.height>144 else{return}
        sidebar.frame=NSRect(x:0,y:0,width:172,height:size.height)
        back.frame=NSRect(x:20,y:22,width:132,height:28)
        for button in buttons{button.frame=NSRect(x:12,y:106+button.tag*40,width:148,height:36)}
        heading.frame=NSRect(x:204,y:32,width:max(100,size.width-420),height:27)
        detail.frame=NSRect(x:204,y:69,width:max(100,size.width-250),height:18)
        importButton.frame=NSRect(x:size.width-162,y:31,width:130,height:30)
        scroll.frame=NSRect(x:204,y:108,width:max(1,size.width-236),height:max(1,size.height-144))
        status.frame=NSRect(x:204,y:size.height-28,width:max(1,size.width-236),height:16)
        let width=scroll.contentSize.width
        document.frame=NSRect(x:0,y:0,width:width,height:max(rows.fittingSize.height,scroll.contentSize.height))
        document.layoutSubtreeIfNeeded()
        let height=rows.fittingSize.height
        document.frame.size.height=max(height,scroll.contentSize.height)
    }
    @objc private func goBack(){onBack?()}
    @objc private func changeTab(_ sender:NSButton){tab=sender.tag;render();layoutContent()}
    private func group(_ name:String){
        let container=NSView(),label=Theme.label(name,size:11,weight:.semibold);label.textColor=Theme.secondary
        container.addSubview(label);label.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([container.heightAnchor.constraint(equalToConstant:46),label.leadingAnchor.constraint(equalTo:container.leadingAnchor),label.bottomAnchor.constraint(equalTo:container.bottomAnchor,constant:-10)])
        append(container)
    }
    private func append(_ row:NSView){rows.addArrangedSubview(row);row.widthAnchor.constraint(equalTo:rows.widthAnchor).isActive=true}
    private func icon(_ id:String,plugin:Bool=false)->NSImageView{let image=NSImageView();image.image=plugin ? pluginIcons[id] ?? PluginIcon.builtin(id) ?? PluginIcon.fallback:PluginIcon.settings(id);image.imageScaling = .scaleProportionallyUpOrDown;let size:CGFloat=plugin ? 30:20;image.widthAnchor.constraint(equalToConstant:size).isActive=true;image.heightAnchor.constraint(equalToConstant:size).isActive=true;return image}
    private func render(){
        buttons.forEach{$0.selected=$0.tag==tab};heading.stringValue=tab==0 ? "快捷键":"插件管理";detail.stringValue=tab==0 ? "点击组合键修改，退格清除，Esc 取消":"管理内置功能与本地插件";importButton.isHidden=tab==0
        document.subviews.forEach{$0.removeFromSuperview()};status.stringValue=""
        rows=NSStackView();rows.orientation = .vertical;rows.alignment = .leading;rows.spacing=0;document.addSubview(rows)
        rows.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([rows.leadingAnchor.constraint(equalTo:document.leadingAnchor),rows.trailingAnchor.constraint(equalTo:document.trailingAnchor),rows.topAnchor.constraint(equalTo:document.topAnchor)])
        if tab==0{
            if let featured=shortcutRows.first(where:{$0.id=="launcher"}){append(shortcutRow(featured,featured:true))}
            group("常用操作")
            for id in ["screenshot","recording","fullscreen"]{if let row=shortcutRows.first(where:{$0.id==id}){append(shortcutRow(row))}}
            group("插件快捷键")
            let plugins=shortcutRows.filter{!["launcher","fullscreen","screenshot","recording"].contains($0.id)}
            var order:[String]=[],grouped:[String:[ShortcutSettingsRow]]=[:]
            for row in plugins{let id=String(row.id.split(separator:":")[0]);if grouped[id]==nil{order.append(id)};grouped[id,default:[]].append(row)}
            for id in order{
                guard let commands=grouped[id] else{continue}
                if commands.count==1{let original=commands[0];append(shortcutRow(ShortcutSettingsRow(id:original.id,title:original.group,group:original.group,suggestion:original.suggestion,enabled:original.enabled)))}
                else{
                    let line=SettingsLine(),label=Theme.label(commands[0].group,size:13),count=Theme.label("\(commands.count) 个命令",size:11)
                    count.textColor=Theme.secondary;label.setContentHuggingPriority(.defaultLow,for:.horizontal)
                    let button=PluginGroupToggle(title:collapsedGroups.contains(id) ? "›":"⌄",target:self,action:#selector(toggleGroup(_:)));button.pluginID=id;button.isBordered=false;button.font = .systemFont(ofSize:15)
                    button.widthAnchor.constraint(equalToConstant:20).isActive=true
                    let horizontal=Theme.stack([icon(id),label,count,button],vertical:false,spacing:12);line.addSubview(horizontal);horizontal.pin(to:line)
                    line.heightAnchor.constraint(equalToConstant:51).isActive=true;append(line)
                    if !collapsedGroups.contains(id){for row in commands{append(shortcutRow(row,child:true))}}
                }
            }
            let note=Theme.label("同一组合只能绑定一个操作。全局快捷键可在任何应用中使用，「面板内」仅在轻匣打开时生效。",size:10)
            note.textColor=Theme.secondary;note.maximumNumberOfLines=2;note.lineBreakMode = .byWordWrapping
            let footnote=NSView();footnote.addSubview(note);note.translatesAutoresizingMaskIntoConstraints=false
            NSLayoutConstraint.activate([footnote.heightAnchor.constraint(equalToConstant:64),note.leadingAnchor.constraint(equalTo:footnote.leadingAnchor),note.trailingAnchor.constraint(equalTo:footnote.trailingAnchor,constant:-38),note.topAnchor.constraint(equalTo:footnote.topAnchor,constant:22)])
            append(footnote)
        }else{
            for builtin in [true,false]{
                group(builtin ? "内置插件":"本地插件")
                for plugin in pluginRows.filter({$0.builtin==builtin}){
                    let line=SettingsLine(),title=Theme.label(plugin.name,size:13,weight:.medium),version=Theme.label(plugin.error ?? plugin.version,size:11)
                    version.textColor=Theme.secondary
                    let text=Theme.stack([title,version],spacing:4);text.setContentHuggingPriority(.defaultLow,for:.horizontal)
                    let toggle=PluginToggle();toggle.pluginID=plugin.id;toggle.state=plugin.enabled ? .on:.off;toggle.controlSize = .mini;toggle.target=self;toggle.action=#selector(togglePlugin(_:))
                    let horizontal=Theme.stack([icon(plugin.id,plugin:true),text,toggle],vertical:false,spacing:12)
                    if !plugin.builtin{let remove=PluginRemove(title:"移除",target:self,action:#selector(removePlugin(_:)));remove.pluginID=plugin.id;remove.isBordered=false;remove.font = .systemFont(ofSize:11);remove.contentTintColor=Theme.secondary;horizontal.addArrangedSubview(remove)}
                    line.addSubview(horizontal);horizontal.translatesAutoresizingMaskIntoConstraints=false
                    NSLayoutConstraint.activate([line.heightAnchor.constraint(equalToConstant:64),horizontal.leadingAnchor.constraint(equalTo:line.leadingAnchor),horizontal.trailingAnchor.constraint(equalTo:line.trailingAnchor),horizontal.centerYAnchor.constraint(equalTo:line.centerYAnchor)])
                    append(line)
                }
            }
        }
        view.needsLayout=true
    }
    private func shortcutRow(_ row:ShortcutSettingsRow,featured:Bool=false,child:Bool=false)->NSView{
        let line=SettingsLine()
        let title=Theme.label(row.title,size:featured ? 14:child ? 12:13,weight:featured ? .medium:.regular)
        if child{title.textColor=NSColor(calibratedRed:0.165,green:0.192,blue:0.231,alpha:0.7)}
        let text=Theme.stack([title],spacing:5);text.setContentHuggingPriority(.defaultLow,for:.horizontal)
        if featured{let description=Theme.label("随时打开搜索面板",size:11);description.textColor=Theme.secondary;text.addArrangedSubview(description)}
        let recorder=ShortcutRecorder(id:row.id,value:manager.savedValue(row.id));recorder.widthAnchor.constraint(equalToConstant:104).isActive=true;recorder.heightAnchor.constraint(equalToConstant:30).isActive=true
        recorder.onRecording={ [weak manager,weak recorder] active in
            manager?.recording=active
            manager?.onRecorded=active ? { [weak recorder] value in recorder?.record(value) }:nil
        }
        let apply:(String?)->Void={ [weak self,weak recorder] value in
            guard let self else{return}
            do{if (row.id=="launcher" || row.id=="fullscreen"),value==nil{throw NativeError("这一项不能清除，可以恢复默认")};try self.manager.save(row.id,value:value);recorder?.value=self.manager.values[row.id];self.status.stringValue="";self.render();self.layoutContent()}catch{self.status.stringValue=error.localizedDescription}
        }
        recorder.onSave=apply;recorder.isEnabled=row.enabled
        let symbol=String(row.id.split(separator:":")[0])
        let rowIcon:NSView
        if child{rowIcon=NSView();rowIcon.widthAnchor.constraint(equalToConstant:20).isActive=true}
        else if featured{let box=NSView();box.wantsLayer=true;box.layer?.cornerRadius=10;box.layer?.backgroundColor=NSColor(white:0,alpha:0.035).cgColor;box.layer?.borderWidth=0.7;box.layer?.borderColor=NSColor(white:0,alpha:0.09).cgColor;box.widthAnchor.constraint(equalToConstant:36).isActive=true;box.heightAnchor.constraint(equalToConstant:36).isActive=true;let image=icon(symbol);box.addSubview(image);image.translatesAutoresizingMaskIntoConstraints=false;NSLayoutConstraint.activate([image.centerXAnchor.constraint(equalTo:box.centerXAnchor),image.centerYAnchor.constraint(equalTo:box.centerYAnchor)]);rowIcon=box}
        else{rowIcon=icon(symbol)}
        var items:[NSView]=[rowIcon,text]
        if !row.enabled{let label=Theme.label("插件已停用",size:11);label.textColor=Theme.secondary;items.append(label)}
        if let error=manager.errors[row.id]{let label=Theme.label(error,size:11);label.textColor = .systemRed;label.lineBreakMode = .byTruncatingTail;label.widthAnchor.constraint(lessThanOrEqualToConstant:160).isActive=true;items.append(label)}
        if row.id=="fullscreen"{let tag=Theme.label("面板内",size:10);tag.textColor=Theme.secondary;items.append(tag)}
        let fallback=row.id=="launcher" ? "Alt+Space":row.id=="fullscreen" ? "Super+Control+F":nil
        if row.enabled,let value=fallback ?? row.suggestion,(try? ShortcutBinding(manager.savedValue(row.id) ?? "")) != (try? ShortcutBinding(value)){
            let option=ShortcutSuggestion(title:fallback != nil ? "恢复默认":"建议 \((try? ShortcutBinding(value).display) ?? value)",target:nil,action:nil)
            option.isBordered=false;option.font = .systemFont(ofSize:11);option.contentTintColor=Theme.secondary;option.handler={apply(value)};option.target=option;option.action=#selector(ShortcutSuggestion.choose);items.append(option)
        }
        items.append(recorder)
        let horizontal=Theme.stack(items,vertical:false,spacing:12);line.addSubview(horizontal);horizontal.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([line.heightAnchor.constraint(equalToConstant:featured ? 72:child ? 43:51),horizontal.leadingAnchor.constraint(equalTo:line.leadingAnchor),horizontal.trailingAnchor.constraint(equalTo:line.trailingAnchor),horizontal.centerYAnchor.constraint(equalTo:line.centerYAnchor)])
        return line
    }
    @objc private func toggleGroup(_ sender:PluginGroupToggle){if collapsedGroups.contains(sender.pluginID){collapsedGroups.remove(sender.pluginID)}else{collapsedGroups.insert(sender.pluginID)};render();layoutContent()}
    @objc private func togglePlugin(_ sender:PluginToggle){do{try onEnable?(sender.pluginID,sender.state == .on);onReload?()}catch{sender.state=sender.state == .on ? .off:.on;status.stringValue=error.localizedDescription}}
    @objc private func removePlugin(_ sender:PluginRemove){
        guard let window=view.window else{return}
        let id=sender.pluginID
        let name=pluginRows.first{$0.id==id}?.name ?? id
        let alert=NSAlert();alert.messageText="移除本地插件「\(name)」？";alert.informativeText="插件目录会移到废纸篓，已保存的数据保留。";alert.addButton(withTitle:"移除");alert.addButton(withTitle:"取消")
        alert.window.level = .modalPanel
        alert.beginSheetModal(for:window){ [weak self] response in
            guard response == .alertFirstButtonReturn,let self else{return}
            do{try onRemove?(id);onReload?()}catch{status.stringValue=error.localizedDescription}
        }
    }
    @objc private func importPlugin(){
        guard let window=view.window else{return}
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.allowsMultipleSelection=false
        panel.title="导入本地插件";panel.prompt="选择插件文件夹"
        panel.level = .modalPanel
        panel.beginSheetModal(for:window){ [weak self] response in
            guard response == .OK,let url=panel.url,let self else{return}
            do{try onImport?(url);onReload?()}catch{status.stringValue=error.localizedDescription}
        }
    }
}
@MainActor final class PluginToggle:NSSwitch{var pluginID=""}
@MainActor final class PluginRemove:NSButton{var pluginID=""}

@MainActor private final class ShortcutSuggestion:NSButton{var handler:(()->Void)?;@objc func choose(){handler?()}}
@MainActor private final class PluginGroupToggle:NSButton{var pluginID=""}
