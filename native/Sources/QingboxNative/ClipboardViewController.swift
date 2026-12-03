import AppKit
import QingboxCore

@MainActor final class ClipboardViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let service: ClipboardService
    private let table = NSTableView()
    private let search = NSSearchField()
    private let filter = NSSegmentedControl(labels:["全部","文本","图片","文件"],trackingMode:.selectOne,target:nil,action:nil)
    private let status = NSTextField(labelWithString:"双击记录，复制原始内容")
    private var selectedImageID:Int64?
    private weak var selectedImageCard:NSView?
    private var tabs:[ToolButton] = []
    private var records: [ClipboardRecord] = []
    init(service: ClipboardService) { self.service = service; super.init(nibName:nil,bundle:nil) }
    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
    override func loadView() {
        view=ToolUI.panel();search.placeholderString="搜索剪贴板历史";search.delegate=self;search.controlSize = .small
        filter.selectedSegment=0
        tabs=["全部","文本","图片","文件"].enumerated().map { index,title in let b=ToolUI.button(title,target:self,action:#selector(selectCategory));b.tag=index;b.quiet=true;b.font = .systemFont(ofSize:12);return b }
        let toolbar=ToolUI.bar(tabs+[ToolUI.spacer(),search],height:56,padding:16)
        search.widthAnchor.constraint(equalToConstant:155).isActive=true
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("内容"));table.addTableColumn(column);table.headerView=nil;table.backgroundColor = .clear;table.intercellSpacing=NSSize(width:0,height:8)
        table.delegate=self;table.dataSource=self;table.target=self;table.doubleAction=#selector(copySelected)
        let scroll=NSScrollView();scroll.drawsBackground=false;scroll.hasVerticalScroller=true;scroll.scrollerStyle = .overlay;scroll.documentView=table;scroll.contentInsets=NSEdgeInsets(top:12,left:14,bottom:12,right:14)
        let copy=ToolUI.button("复制所选",target:self,action:#selector(copySelected),primary:true)
        status.font = .systemFont(ofSize:10);status.textColor=Theme.secondary;status.lineBreakMode = .byTruncatingTail
        let footer=ToolUI.bar([status,ToolUI.spacer(),copy],height:35,padding:16,wash:true)
        ToolUI.fill(ToolUI.stack([toolbar,ToolUI.line(),scroll,ToolUI.line(),footer]),in:view)
        service.onChange = { [weak self] in self?.reload() };reload()
    }
    @objc private func selectCategory(_ sender:NSButton) {filter.selectedSegment=sender.tag;selectedImageID=nil;table.selectionHighlightStyle=sender.tag == 2 ? .none:.regular;reload()}
    @objc private func reload() {
        do {
            let kinds = ["all","text","image","file"]
            let all=try service.records(kind:"all")
            for (index,tab) in tabs.enumerated() { let count=index == 0 ? all.count : all.filter {$0.kind == kinds[index]}.count;tab.title=["全部","文本","图片","文件"][index]+"  \(count)";tab.selected=index == filter.selectedSegment;tab.invalidateIntrinsicContentSize() }
            let selectedID=records.indices.contains(table.selectedRow) ? records[table.selectedRow].id:nil
            records = all.filter {filter.selectedSegment == 0 || $0.kind == kinds[max(0,filter.selectedSegment)]}.filter { search.stringValue.isEmpty || $0.preview.localizedCaseInsensitiveContains(search.stringValue) }
            table.reloadData();if filter.selectedSegment != 2,let selectedID,let index=records.firstIndex(where:{$0.id==selectedID}){table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)};status.stringValue = "\(records.count) 条记录 · 双击复制，图片仅显示缩略图"
        } catch { status.stringValue = error.localizedDescription }
    }
    func controlTextDidChange(_ obj: Notification) { reload() }
    func numberOfRows(in tableView: NSTableView) -> Int {filter.selectedSegment == 2 ? (records.count+1)/2:records.count}
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int) -> NSTableRowView? {ToolRowView()}
    func tableView(_ tableView:NSTableView,heightOfRow row:Int) -> CGFloat {filter.selectedSegment == 2 || records[row].kind == "image" ? 206:112}
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if filter.selectedSegment == 2 {
            let first=makeCard(index:row*2);let second:NSView=row*2+1 < records.count ? makeCard(index:row*2+1):NSView()
            let grid=Theme.stack([first,second],vertical:false,spacing:12);grid.distribution = .fillEqually;grid.alignment = .height
            return grid
        }
        return makeCard(index:row)
    }
    private func makeCard(index:Int) -> NSView {
        let record=records[index];let card=ToolUI.panel(NSColor.white.withAlphaComponent(0.38));card.layer?.cornerRadius=10;card.layer?.borderWidth=1;card.layer?.borderColor=(filter.selectedSegment == 2 && selectedImageID == record.id ? Theme.accent.withAlphaComponent(0.28):ToolUI.border).cgColor;if filter.selectedSegment == 2 && selectedImageID == record.id {card.layer?.backgroundColor=ToolUI.selected.cgColor;selectedImageCard=card}
        let content:NSView
        if record.kind == "image" {
            let image=ToolThumbnailView();image.image=NSImage(data:record.thumbnail);image.imageScaling = .scaleProportionallyUpOrDown;image.heightAnchor.constraint(equalToConstant:160).isActive=true;content=image
        } else {
            let label=ToolUI.label(record.preview,size:13,secondary:false);label.maximumNumberOfLines=3;label.lineBreakMode = .byTruncatingTail;label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            if record.kind == "file" {let icon=NSImageView(image:NSImage(systemSymbolName:"doc",accessibilityDescription:"文件")!);icon.contentTintColor=Theme.accent;icon.widthAnchor.constraint(equalToConstant:38).isActive=true;content=Theme.stack([icon,label],vertical:false,spacing:12)} else {content=label}
        }
        let kind=["text":"文本","file":"文件","image":"图片"][record.kind] ?? "记录"
        let timestamp=(record.dictionary["createdAt"] as? NSNumber)?.doubleValue ?? 0
        let date=Date(timeIntervalSince1970:timestamp/1000)
        let time=timestamp > 0 ? date.formatted(date:.omitted,time:.shortened):""
        let metadata=Theme.stack([ToolUI.label(kind,size:10),ToolUI.label(time,size:10),ToolUI.spacer(),ToolUI.label("双击复制",size:10)],vertical:false,spacing:10)
        let stack=Theme.stack([content,metadata],spacing:11);stack.alignment = .leading;content.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true;metadata.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true
        ToolUI.fill(stack,in:card,insets:NSEdgeInsets(top:record.kind == "image" ? 8:13,left:record.kind == "image" ? 8:15,bottom:10,right:record.kind == "image" ? 8:15));if filter.selectedSegment == 2 {card.identifier=NSUserInterfaceItemIdentifier(String(index));let click=NSClickGestureRecognizer(target:self,action:#selector(selectImage));card.addGestureRecognizer(click);let double=NSClickGestureRecognizer(target:self,action:#selector(copyImage));double.numberOfClicksRequired=2;card.addGestureRecognizer(double)};let cell=NSView();ToolUI.fill(card,in:cell,insets:NSEdgeInsets(top:0,left:3,bottom:0,right:3));return cell
    }
    @objc private func selectImage(_ gesture:NSClickGestureRecognizer) {selectedImageID=gesture.view?.identifier.flatMap {Int($0.rawValue)}.flatMap{records.indices.contains($0) ? records[$0].id:nil};selectedImageCard?.layer?.borderColor=ToolUI.border.cgColor;selectedImageCard?.layer?.backgroundColor=NSColor.white.withAlphaComponent(0.38).cgColor;selectedImageCard=gesture.view;gesture.view?.layer?.borderColor=Theme.accent.withAlphaComponent(0.28).cgColor;gesture.view?.layer?.backgroundColor=ToolUI.selected.cgColor}
    @objc private func copyImage(_ gesture:NSClickGestureRecognizer) {selectedImageID=gesture.view?.identifier.flatMap {Int($0.rawValue)}.flatMap{records.indices.contains($0) ? records[$0].id:nil};copySelected()}
    @objc private func copySelected() {
        let index=filter.selectedSegment == 2 ? (selectedImageID.flatMap{id in records.firstIndex{$0.id==id}} ?? -1):table.selectedRow
        guard records.indices.contains(index) else { return }
        do { try service.copy(id:records[index].id); status.stringValue = "已复制" } catch { status.stringValue = error.localizedDescription }
    }
}
