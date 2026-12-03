import AppKit
import QingboxCore

@MainActor final class HostsViewController: NSViewController, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate {
    private let service: HostsService
    private let table = NSTableView()
    private let editor = NSTextView()
    private let systemEditor = NSTextView()
    private let titleField = NSTextField()
    private let enabled = ToolToggleButton(frame:.zero)
    private let search = NSSearchField()
    private let status = NSTextField(labelWithString:"⌘S 保存当前分组，开关立即应用")
    private let saveButton = ToolUI.button("保存",target:nil,action:NSSelectorFromString("save"))
    private let mode = NSSegmentedControl(labels:["当前分组","系统 Hosts"],trackingMode:.selectOne,target:nil,action:nil)
    private var groups: [HostsGroup] = []
    private var version = ""
    private var selected: Int?
    private var failureAlert:NSAlert?
    private var confirmationAlert:NSAlert?
    private struct Draft:Equatable{var name:String;var content:String}
    private var drafts:[String:Draft]=[:]
    private var saving=false
    init(service: HostsService) { self.service = service; super.init(nibName:nil,bundle:nil) }
    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
    override func loadView() {
        view = ToolUI.panel()
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("分组"));table.addTableColumn(column);table.headerView=nil;table.delegate=self;table.dataSource=self;table.rowHeight=54;table.backgroundColor = .clear;table.selectionHighlightStyle = .regular;table.intercellSpacing=NSSize(width:0,height:4)
        let list=NSScrollView();list.drawsBackground=false;list.hasVerticalScroller=true;list.scrollerStyle = .overlay;list.documentView=table
        let add=ToolUI.button("＋",target:self,action:#selector(addGroup))
        let heading=ToolUI.bar([ToolUI.label("分组",size:10),ToolUI.spacer(),add],height:50,padding:16,wash:true)
        let note=ToolUI.bar([ToolUI.label("启用的分组将合并到系统 Hosts",size:9)],height:46,padding:16,wash:true)
        let left=ToolUI.stack([heading,list,note]);left.wantsLayer=true;left.layer?.backgroundColor=ToolUI.wash.cgColor;left.widthAnchor.constraint(equalToConstant:180).isActive=true
        let textScroll=ToolUI.editor(editor,size:12,inset:16)
        let systemScroll=ToolUI.editor(systemEditor,size:12,inset:15);systemEditor.isEditable=false;systemScroll.isHidden=true
        titleField.placeholderString="分组名称";titleField.isBordered=false;titleField.drawsBackground=false;titleField.font = .systemFont(ofSize:15,weight:.medium);titleField.textColor=Theme.ink;titleField.focusRingType = .none;titleField.delegate=self
        enabled.target=self;enabled.action=#selector(toggleEnabled);enabled.font = .systemFont(ofSize:10);enabled.contentTintColor=Theme.accent
        mode.selectedSegment=0;mode.target=self;mode.action=#selector(switchMode);mode.segmentStyle = .smallSquare;mode.controlSize = .small;mode.isHidden=true
        search.placeholderString="在当前编辑器中查找";search.delegate=self;search.isHidden=true
        let findButton=ToolUI.button("⌕",target:self,action:#selector(showFind));findButton.font = .systemFont(ofSize:20)
        let remove=ToolUI.button("删除",target:self,action:#selector(removeGroup));remove.contentTintColor = .systemRed
        saveButton.primary=true;saveButton.target=self;saveButton.action=#selector(save)
        saveButton.toolTip="保存当前分组（⌘S）"
        let editorHeading=ToolUI.bar([titleField,ToolUI.label("启用",size:9),enabled,findButton,remove,saveButton],height:60,padding:20)
        let editors=ToolUI.stack([textScroll,systemScroll])
        let right=ToolUI.stack([editorHeading,ToolUI.line(),search,editors])
        let divider=ToolUI.panel(ToolUI.border);divider.widthAnchor.constraint(equalToConstant:1).isActive=true
        let body=Theme.stack([left,divider,right],vertical:false,spacing:0);body.alignment = .height
        let system=ToolUI.button("系统 Hosts",target:self,action:#selector(showSystem))
        let refreshButton=ToolUI.button("刷新",target:self,action:#selector(refresh))
        status.font = .systemFont(ofSize:9);status.textColor=Theme.secondary;status.lineBreakMode = .byTruncatingTail
        let footer=ToolUI.bar([status,ToolUI.spacer(),system,refreshButton],height:34,padding:18,wash:true)
        let stack=ToolUI.stack([body,ToolUI.line(),footer]);ToolUI.fill(stack,in:view)
        NotificationCenter.default.addObserver(self,selector:#selector(editorChanged),name:NSText.didChangeNotification,object:editor)
        refresh()
    }
    @objc private func editorChanged() {ToolUI.syntax(editor,kind:"Hosts");commitEditor();table.reloadData();updateControls()}
    @objc private func showFind() {
        let active=mode.selectedSegment == 0 ? editor : systemEditor
        view.window?.makeFirstResponder(active)
        let sender=NSMenuItem();sender.tag=NSTextFinder.Action.showFindInterface.rawValue;active.performFindPanelAction(sender)
    }
    @objc private func showSystem() { mode.selectedSegment = mode.selectedSegment == 0 ? 1:0;switchMode() }
    private func commitEditor() {
        guard let selected,groups.indices.contains(selected) else{return}
        let group=groups[selected],draft=Draft(name:titleField.stringValue,content:editor.string)
        drafts[group.id] = !saving && draft == Draft(name:group.name,content:group.content) ? nil:draft
    }
    private func updateControls() {
        let group=selected.flatMap{groups.indices.contains($0) ? groups[$0]:nil}
        enabled.state=group?.enabled == true ? .on:.off;enabled.isEnabled=group != nil && !saving && mode.selectedSegment==0
        saveButton.isEnabled = !saving && mode.selectedSegment==0 && group.map{drafts[$0.id] != nil} == true
    }
    private func display(_ index: Int?) {
        selected = index
        let group = index.flatMap { groups.indices.contains($0) ? groups[$0] : nil }
        let draft=group.flatMap{drafts[$0.id]},name=draft?.name ?? group?.name ?? "",content=draft?.content ?? group?.content ?? ""
        if titleField.stringValue != name{titleField.stringValue=name};if editor.string != content{editor.string=content}
        titleField.isEnabled = group != nil; editor.isEditable = group != nil;updateControls();ToolUI.syntax(editor,kind:"Hosts")
    }
    private var selectedID:String?{selected.flatMap{groups.indices.contains($0) ? groups[$0].id:nil}}
    private func receive(_ value:[String:Any],focus:String?) throws {
        groups=try JSONDecoder().decode([HostsGroup].self,from:JSONSerialization.data(withJSONObject:value["groups"]!));version=value["version"] as! String;systemEditor.string=value["systemHosts"] as! String
        drafts=drafts.filter{id,draft in groups.contains{$0.id==id && (draft.name != $0.name || draft.content != $0.content)}}
        let index=focus.flatMap{id in groups.firstIndex{$0.id==id}} ?? (groups.isEmpty ? nil:0)
        selected=nil;table.reloadData();display(index)
        if let index{table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)}
    }
    @objc private func refresh() {
        guard !saving else{return};commitEditor()
        do {
            let value=try service.snapshot();try receive(value,focus:selectedID)
            showStatus(value["synced"] as? Bool == true ? "分组与系统内容一致" : "系统内容已变化，保存前请检查启用分组")
        } catch { showStatus(error.localizedDescription,failure:true) }
    }
    @objc private func addGroup() {
        guard !saving else{return};commitEditor()
        var number=groups.count+1;while groups.contains(where:{$0.name=="新分组 \(number)"}){number+=1}
        let group=HostsGroup(id:UUID().uuidString,name:"新分组 \(number)",content:"",enabled:false)
        apply(groups+[group],focus:group.id)
    }
    @objc private func removeGroup() {
        guard !saving,let selected,groups.indices.contains(selected),let window=view.window,window.attachedSheet==nil else{return}
        commitEditor();let group=groups[selected],alert=NSAlert();alert.alertStyle = .warning
        alert.messageText="删除分组「\(drafts[group.id]?.name ?? group.name)」？";alert.informativeText="删除后将立即应用分组配置。";alert.addButton(withTitle:"取消");alert.addButton(withTitle:"删除")
        alert.window.level = .modalPanel;confirmationAlert=alert
        alert.beginSheetModal(for:window){[weak self] response in
            guard let self else{return};self.confirmationAlert=nil
            guard response == .alertSecondButtonReturn,!self.saving,self.groups.contains(where:{$0.id==group.id}) else{return}
            self.commitEditor();self.apply(self.groups.filter{$0.id != group.id})
        }
    }
    private func toggle(_ index:Int,to value:Bool) {
        guard !saving,groups.indices.contains(index) else{updateControls();table.reloadData();return}
        commitEditor();var next=groups
        if let draft=drafts[next[index].id]{next[index].name=draft.name;next[index].content=draft.content}
        next[index].enabled=value;apply(next)
    }
    @objc private func toggleRow(_ sender:NSButton) {toggle(sender.tag,to:sender.state == .on)}
    @objc private func toggleEnabled() {guard let selected else{return};toggle(selected,to:enabled.state == .on)}
    @objc private func switchMode() { editor.enclosingScrollView?.isHidden = mode.selectedSegment != 0; systemEditor.enclosingScrollView?.isHidden = mode.selectedSegment == 0;updateControls();find() }
    @objc func save() {
        guard !saving,mode.selectedSegment==0,!editor.hasMarkedText(),(titleField.currentEditor() as? NSTextView)?.hasMarkedText() != true else{return}
        commitEditor();guard let selected,groups.indices.contains(selected),let draft=drafts[groups[selected].id] else{return}
        var next=groups;next[selected].name=draft.name;next[selected].content=draft.content;apply(next)
    }
    private func apply(_ next:[HostsGroup],focus:String?=nil) {
        guard !saving else{return}
        let values=next.map(\.dictionary),originalVersion=version;saving=true;updateControls();table.reloadData()
        showStatus("正在保存并应用…")
        Task { [weak self] in
            guard let self else { return }; defer {saving=false;updateControls();table.reloadData()}
            do {
                let after=try await service.save(groups:values,version:originalVersion);commitEditor()
                try receive(after,focus:focus ?? selectedID);showStatus(after["notice"] as? String ?? "已保存")
            }
            catch {
                commitEditor();if let snapshot=try? service.snapshot(){try? receive(snapshot,focus:selectedID)}
                updateControls();table.reloadData()
                showFailure(error)
            }
        }
    }
    private func showStatus(_ message:String,failure:Bool=false) {
        status.stringValue=message;status.toolTip=message
        status.textColor=failure ? NSColor(calibratedRed:184/255,green:58/255,blue:58/255,alpha:1):Theme.secondary
        status.font = .systemFont(ofSize:failure ? 11:9,weight:failure ? .semibold:.regular)
    }
    private func showFailure(_ error:Error) {
        showStatus("切换失败：\(error.localizedDescription)",failure:true)
        guard failureAlert==nil,let window=view.window,window.isVisible,window.attachedSheet==nil else{return}
        let alert=NSAlert();alert.alertStyle = .critical;alert.messageText="Hosts 切换失败"
        alert.informativeText=error.localizedDescription+"\n\n请处理上述问题后重试。";alert.addButton(withTitle:"知道了")
        alert.window.level = .modalPanel;failureAlert=alert
        alert.beginSheetModal(for:window){[weak self] _ in self?.failureAlert=nil}
    }
    func numberOfRows(in tableView: NSTableView) -> Int { groups.count }
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int) -> NSTableRowView? {ToolRowView()}
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        let name=ToolUI.label(drafts[groups[row].id]?.name ?? groups[row].name,size:12,secondary:false);name.font = .systemFont(ofSize:12,weight:.medium)
        let detail=ToolUI.label(drafts[groups[row].id] != nil ? "未保存":groups[row].enabled ? "已启用" : "未启用",size:9)
        let labels=Theme.stack([name,detail],spacing:5)
        let dot=ToolToggleButton(frame:.zero);dot.state=groups[row].enabled ? .on:.off;dot.tag=row;dot.target=self;dot.action=#selector(toggleRow);dot.isEnabled = !saving
        let row=Theme.stack([labels,ToolUI.spacer(),dot],vertical:false,spacing:8);let cell=NSView();ToolUI.fill(row,in:cell,insets:NSEdgeInsets(top:7,left:18,bottom:7,right:16));return cell
    }
    func tableViewSelectionDidChange(_ notification: Notification) { commitEditor(); display(groups.indices.contains(table.selectedRow) ? table.selectedRow : nil) }
    func controlTextDidChange(_ obj: Notification) {if (obj.object as? NSTextField) === titleField{commitEditor();table.reloadData();updateControls()}else{find()}}
    private func find() {
        let active = mode.selectedSegment == 0 ? editor : systemEditor
        guard !search.stringValue.isEmpty else { return }
        let range = (active.string as NSString).range(of:search.stringValue,options:.caseInsensitive)
        if range.location != NSNotFound { active.setSelectedRange(range); active.scrollRangeToVisible(range); showStatus("已定位当前编辑器中的匹配内容") }
        else { showStatus("当前编辑器中没有匹配内容") }
    }
}
