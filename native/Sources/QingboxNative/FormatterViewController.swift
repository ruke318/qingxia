import AppKit
import QingboxCore

@MainActor final class FormatterViewController: NSViewController, NSTextFieldDelegate {
    private let database: Database
    private let editor=FormatterTextView(), query=FormatterQueryField(), status=NSTextField(labelWithString:"")
    private let lineCount=NSTextField(labelWithString:"")
    private let result=NSTextView()
    private var saveTimer:Timer?
    private var latestDraft:String?
    private var resultPane:NSView?, queryBar:NSView?, queryDivider:NSView?
    private var queryHistory:[String]=[]
    private var historyIndex = -1
    private var copyButtons:[ToolButton]=[]
    var preferredFirstResponder: NSResponder { editor }
    init(database:Database) {self.database=database;super.init(nibName:nil,bundle:nil)}
    required init?(coder:NSCoder) {fatalError("不支持从归档加载")}
    override func loadView() {
        view=ToolUI.panel()
        let scroll=ToolUI.editor(editor,gutter:true)
        editor.string=(try? database.pluginValue(pluginID:"json-tools",key:"draft")) as? String ?? ""
        editor.normalizePaste = { [weak self] source in self?.normalized(source) ?? source }
        editor.focusQuery = { [weak self] in guard let self, detectedType == "JSON" else {return};view.window?.makeFirstResponder(query);query.selectText(nil) }
        query.placeholderString="⌘F 查询 JSONPath，如 data.list[*].id、..name、list[?(@.age > 18)]";query.target=self;query.action=#selector(runQuery);query.delegate=self;query.font = .monospacedSystemFont(ofSize:13,weight:.regular);query.focusRingType = .none;query.isBezeled=false;query.isBordered=false;query.drawsBackground=false;query.textColor=Theme.ink;query.lineBreakMode = .byTruncatingTail;query.placeholderAttributedString=NSAttributedString(string:query.placeholderString ?? "",attributes:[.font:NSFont.monospacedSystemFont(ofSize:13,weight:.regular),.foregroundColor:Theme.secondary.withAlphaComponent(0.65)]);query.setContentHuggingPriority(.defaultLow,for:.horizontal);query.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        queryHistory=(try? database.pluginValue(pluginID:"json-tools",key:"queryHistory")) as? [String] ?? []
        result.isEditable=false;let output=ToolUI.editor(result,size:12,inset:12)
        let resultCopy=ToolUI.button("复制结果",target:self,action:#selector(copyResult),primary:true)
        let pane=ToolUI.stack([ToolUI.bar([ToolUI.label("查询结果"),ToolUI.spacer(),resultCopy],height:36,padding:18,wash:true),ToolUI.line(),output]);pane.isHidden=true;resultPane=pane
        let workspace=Theme.stack([scroll,pane],vertical:false,spacing:0);workspace.alignment = .height;workspace.setContentHuggingPriority(.defaultLow,for:.vertical);workspace.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        pane.widthAnchor.constraint(equalTo:workspace.widthAnchor,multiplier:0.44).isActive=true
        let icon=FormatterQueryIcon();icon.widthAnchor.constraint(equalToConstant:15).isActive=true;icon.heightAnchor.constraint(equalToConstant:15).isActive=true
        let queryBar=ToolUI.bar([icon,query,ToolUI.label("↑↓ 历史 · Esc 清空",size:10)],height:42,padding:24);self.queryBar=queryBar
        status.font = .systemFont(ofSize:10);status.textColor=Theme.secondary;status.lineBreakMode = .byTruncatingTail;status.setContentHuggingPriority(.defaultLow,for:.horizontal);status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        lineCount.font = .monospacedDigitSystemFont(ofSize:10,weight:.regular);lineCount.textColor=Theme.secondary
        let statusBar=ToolUI.bar([ToolUI.label("●",size:8),status,ToolUI.spacer(),lineCount],height:30,padding:24)
        let copy=ToolUI.button("格式化复制",target:self,action:#selector(copyText),primary:true)
        let compact=ToolUI.button("{}  压缩复制",target:self,action:#selector(copyCompact))
        let escaped=ToolUI.button("\"{}\"  压缩转义复制",target:self,action:#selector(copyEscaped))
        copyButtons=[copy,compact,escaped]
        let buttons=Theme.stack(copyButtons,vertical:false,spacing:10);buttons.distribution = .fillEqually
        let actions=ToolUI.panel(ToolUI.wash);ToolUI.fill(buttons,in:actions,insets:NSEdgeInsets(top:13,left:22,bottom:17,right:22));actions.heightAnchor.constraint(equalToConstant:74).isActive=true;actions.setContentHuggingPriority(.required,for:.vertical);actions.setContentCompressionResistancePriority(.required,for:.vertical)
        let divider=ToolUI.line();queryDivider=divider
        let rootStack=ToolUI.stack([workspace,divider,queryBar,statusBar,ToolUI.line(),actions]);rootStack.distribution = .fill
        ToolUI.fill(rootStack,in:view)
        NotificationCenter.default.addObserver(self,selector:#selector(changed),name:NSText.didChangeNotification,object:editor)
        updateStatus()
    }
    private var detectedType:String {detectType(editor.string)}
    private func detectType(_ source:String) -> String {
        let text=source.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.hasPrefix("<") else {return "JSON"}
        if text.lowercased().hasPrefix("<?xml") {return "XML"}
        let pattern="(?i)^<!doctype\\s+html|</?(html|head|body|div|span|p|a|br|img|meta|link|script|style|table|tr|td|ul|ol|li|input|form|button|label|section|header|footer|nav|main|h[1-6])[\\s>/]"
        return String(text.prefix(4000)).range(of:pattern,options:.regularExpression) != nil ? "HTML":"XML"
    }
    private func normalized(_ source:String) -> String {
        let kind=detectType(source)
        if let formatted=try? TextFormatter.format(source,type:kind){return formatted}
        guard kind=="JSON" else {return source}
        let trimmed=source.trimmingCharacters(in:.whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else {return source}
        return (try? TextFormatter.looseJson(source)) ?? source
    }
    private func updateStatus() {
        let kind=detectedType;let empty=editor.string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        ToolUI.syntax(editor,kind:kind);queryBar?.isHidden=kind != "JSON";queryDivider?.isHidden=kind != "JSON"
        if kind != "JSON" {resultPane?.isHidden=true}
        lineCount.stringValue="\(editor.string.components(separatedBy:"\n").count) 行"
        copyButtons.forEach {$0.isEnabled = !empty}
        status.textColor=Theme.secondary
        if empty {status.stringValue="支持 JSON、转义 JSON、HTML 与 XML"}
        else if kind != "JSON" {status.stringValue="\(kind) 内容"}
        else {do {_ = try TextFormatter.json(editor.string);status.stringValue="有效 JSON"} catch {status.stringValue=error.localizedDescription;status.textColor = .systemRed}}
    }
    @objc private func changed() {
        latestDraft=editor.string
        updateStatus();if detectedType == "JSON" && !query.stringValue.isEmpty {evaluateQuery()}
        saveTimer?.invalidate();saveTimer=Timer.scheduledTimer(withTimeInterval:0.4,repeats:false) { [weak self] _ in
            guard let self else {return};try? database.setPluginValue(editor.string,pluginID:"json-tools",key:"draft")
        }
    }
    @objc private func copyResult() {writeClipboard(result.string,message:"已复制查询结果")}
    @objc private func copyText() {do {writeClipboard(try TextFormatter.format(editor.string,type:detectedType),message:"已复制格式化 \(detectedType)")} catch {status.stringValue=error.localizedDescription}}
    private func compactText() throws -> String {
        if detectedType == "JSON" {return try TextFormatter.json(editor.string,compact:true)}
        return try TextFormatter.compactMarkup(editor.string,type:detectedType)
    }
    @objc private func copyCompact() {do {writeClipboard(try compactText(),message:"已复制压缩 \(detectedType)")} catch {status.stringValue=error.localizedDescription}}
    @objc private func copyEscaped() {do {let compact=try compactText();let data=try JSONSerialization.data(withJSONObject:compact,options:[.fragmentsAllowed,.withoutEscapingSlashes]);writeClipboard(String(decoding:data,as:UTF8.self),message:"已复制压缩转义 \(detectedType)")} catch {status.stringValue=error.localizedDescription}}
    private func writeClipboard(_ text:String,message:String) {NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string);status.stringValue=message}
    private func evaluateQuery() {
        guard detectedType == "JSON",!query.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {resultPane?.isHidden=true;return}
        resultPane?.isHidden=false
        do {result.string=try JSONPathEngine.evaluate(TextFormatter.json(editor.string,compact:true),path:query.stringValue);ToolUI.syntax(result,kind:"JSON")} catch {result.string=error.localizedDescription;ToolUI.applyEditorStyle(to:result)}
    }
    private func rememberQuery() {
        let expression=query.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !expression.isEmpty,(try? JSONPathEngine.evaluate(TextFormatter.json(editor.string,compact:true),path:expression)) != nil else {return}
        queryHistory=Array(([expression]+queryHistory.filter {$0 != expression}).prefix(10));try? database.setPluginValue(queryHistory,pluginID:"json-tools",key:"queryHistory")
    }
    @objc private func runQuery() {evaluateQuery();rememberQuery()}
    func controlTextDidChange(_ obj:Notification) {historyIndex = -1;evaluateQuery()}
    func controlTextDidEndEditing(_ obj:Notification) {rememberQuery()}
    func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {rememberQuery();query.stringValue="";textView.string="";historyIndex = -1;resultPane?.isHidden=true;view.window?.makeFirstResponder(editor);return true}
        if commandSelector == #selector(NSResponder.moveUp(_:)) || commandSelector == #selector(NSResponder.moveDown(_:)) {
            let next=historyIndex+(commandSelector == #selector(NSResponder.moveUp(_:)) ? 1:-1)
            guard next < queryHistory.count else {return true};historyIndex=max(-1,next);query.stringValue=historyIndex < 0 ? "":queryHistory[historyIndex];textView.string=query.stringValue;evaluateQuery();return true
        }
        return false
    }
    deinit {saveTimer?.invalidate();if let latestDraft{try? database.setPluginValue(latestDraft,pluginID:"json-tools",key:"draft")};NotificationCenter.default.removeObserver(self)}
}

@MainActor final class FormatterQueryField:NSTextField {}
@MainActor final class FormatterTextView:ToolEditorTextView {
    var normalizePaste:((String)->String)?
    var focusQuery:(()->Void)?
    override func paste(_ sender:Any?) {
        guard let source=NSPasteboard.general.string(forType:.string) else {super.pasteAsPlainText(sender);return}
        let fullLength=(string as NSString).length
        let ranges=selectedRanges.map(\.rangeValue)
        let replacesAll=ranges.count == 1 && ranges[0].location == 0 && ranges[0].length == fullLength
        guard replacesAll else {
            super.pasteAsPlainText(sender)
            return
        }
        let value=normalizePaste?(source) ?? source
        let fullRange=NSRange(location:0,length:fullLength)
        breakUndoCoalescing()
        if shouldChangeText(in:fullRange,replacementString:value) {
            let attributed=NSAttributedString(string:value,attributes:ToolUI.editorAttributes(for:self))
            textStorage?.replaceCharacters(in:fullRange,with:attributed)
            didChangeText()
            setSelectedRange(NSRange(location:0,length:0))
            ToolUI.syncEditorTypingAttributes(self)
        }
    }
    override func performFindPanelAction(_ sender:Any?) {focusQuery?()}
}
@MainActor private final class FormatterQueryIcon:NSView {
    override func draw(_ dirtyRect:NSRect) {
        Theme.secondary.withAlphaComponent(0.65).setStroke();let path=NSBezierPath(ovalIn:NSRect(x:2,y:5,width:8,height:8));path.lineWidth=1.1;path.stroke();let handle=NSBezierPath();handle.move(to:NSPoint(x:9,y:6));handle.line(to:NSPoint(x:13,y:2));handle.lineWidth=1.1;handle.stroke()
    }
}
