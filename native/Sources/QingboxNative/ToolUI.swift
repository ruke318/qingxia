import AppKit

// 尺寸与透明度对应旧版插件的公共主题和控件样式。
@MainActor enum ToolUI {
    static let border = NSColor(calibratedRed:42/255,green:49/255,blue:59/255,alpha:0.09)
    static let wash = NSColor(calibratedRed:42/255,green:49/255,blue:59/255,alpha:0.035)
    static let selected = Theme.accent.withAlphaComponent(0.16)
    static func panel(_ color:NSColor = .clear) -> NSView { let v=NSView();v.wantsLayer=true;v.layer?.backgroundColor=color.cgColor;return v }
    static func line() -> NSView { let v=panel(border);v.heightAnchor.constraint(equalToConstant:1).isActive=true;return v }
    static func label(_ title:String,size:CGFloat=11,secondary:Bool=true) -> NSTextField { let v=Theme.label(title,size:size);v.textColor=secondary ? Theme.secondary : Theme.ink;return v }
    static func button(_ title:String,target:AnyObject?,action:Selector,primary:Bool=false) -> ToolButton { let b=ToolButton(frame:.zero);b.title=title;b.target=target;b.action=action;b.primary=primary;return b }
    static func fill(_ child:NSView,in parent:NSView,insets:NSEdgeInsets = NSEdgeInsets()) { parent.addSubview(child);child.translatesAutoresizingMaskIntoConstraints=false;NSLayoutConstraint.activate([child.leadingAnchor.constraint(equalTo:parent.leadingAnchor,constant:insets.left),child.trailingAnchor.constraint(equalTo:parent.trailingAnchor,constant:-insets.right),child.topAnchor.constraint(equalTo:parent.topAnchor,constant:insets.top),child.bottomAnchor.constraint(equalTo:parent.bottomAnchor,constant:-insets.bottom)]) }
    static func bar(_ items:[NSView],height:CGFloat,padding:CGFloat=16,wash:Bool=false) -> NSView { let v=panel(wash ? self.wash : .clear);let row=Theme.stack(items,vertical:false,spacing:8);fill(row,in:v,insets:NSEdgeInsets(top:0,left:padding,bottom:0,right:padding));v.heightAnchor.constraint(equalToConstant:height).isActive=true;return v }
    static func spacer() -> NSView { let v=NSView();v.setContentHuggingPriority(.defaultLow,for:.horizontal);return v }
    static func stack(_ items:[NSView]) -> NSStackView { let v=Theme.stack(items,spacing:0);v.alignment = .leading;for child in items {child.widthAnchor.constraint(equalTo:v.widthAnchor).isActive=true};return v }
    static func editor(_ text:NSTextView,size:CGFloat=14,inset:CGFloat=19,gutter:Bool=false) -> NSScrollView {
        let scroll=NSScrollView();scroll.drawsBackground=false;scroll.borderType = .noBorder;scroll.hasVerticalScroller=true;scroll.hasHorizontalScroller=false;scroll.scrollerStyle = .overlay;scroll.documentView=text
        text.isRichText=false;text.drawsBackground=false;text.textColor=Theme.ink;text.insertionPointColor=Theme.accent;text.font = .monospacedSystemFont(ofSize:size,weight:.regular);text.isAutomaticQuoteSubstitutionEnabled=false;text.isAutomaticDashSubstitutionEnabled=false;text.isAutomaticSpellingCorrectionEnabled=false;text.isVerticallyResizable=true;text.isHorizontallyResizable=false;text.autoresizingMask=[.width];text.textContainer?.widthTracksTextView=true;text.textContainerInset=NSSize(width:20,height:inset);text.minSize = .zero;text.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        let paragraph=NSMutableParagraphStyle();paragraph.lineSpacing=size*0.55;text.defaultParagraphStyle=paragraph;text.typingAttributes=[.font:text.font!,.foregroundColor:Theme.ink,.paragraphStyle:paragraph];text.selectedTextAttributes=[.backgroundColor:Theme.accent.withAlphaComponent(0.22)]
        text.usesFindBar=true;text.isIncrementalSearchingEnabled=true
        if gutter { scroll.verticalRulerView=EditorGutterView(textView:text,scrollView:scroll);scroll.hasVerticalRuler=true;scroll.rulersVisible=true }
        return scroll
    }
    static func syntax(_ text:NSTextView,kind:String) {
        guard let storage=text.textStorage else {return};let range=NSRange(location:0,length:storage.length);storage.beginEditing();storage.addAttribute(.foregroundColor,value:Theme.ink,range:range)
        let rules:[(String,NSColor)] = kind == "JSON" ? [("\\b(?:true|false|null|[0-9]+(?:\\.[0-9]+)?)\\b",NSColor(calibratedRed:0.09,green:0.36,blue:0.69,alpha:1))] : kind == "Hosts" ? [("(?m)#.*$",Theme.secondary),("(?m)^\\s*[0-9a-fA-F:.]+",NSColor(calibratedRed:0.09,green:0.36,blue:0.69,alpha:1))] : [("</?[^>]+>",NSColor(calibratedRed:0.48,green:0.29,blue:0.53,alpha:1)),("\"[^\"]*\"",Theme.accent)]
        for (pattern,color) in rules { if let regex=try? NSRegularExpression(pattern:pattern) { for match in regex.matches(in:text.string,range:range) {storage.addAttribute(.foregroundColor,value:color,range:match.range)} } }
        if kind == "JSON",let strings=try? NSRegularExpression(pattern:#""(?:[^"\\]|\\.)*""#) {
            let source=text.string as NSString
            for match in strings.matches(in:text.string,range:range) {let tail=source.substring(from:NSMaxRange(match.range)).trimmingCharacters(in:.whitespacesAndNewlines);let color=tail.hasPrefix(":") ? NSColor(calibratedRed:0.48,green:0.29,blue:0.53,alpha:1):Theme.accent;storage.addAttribute(.foregroundColor,value:color,range:match.range)}
        }
        storage.endEditing()
    }
}

@MainActor final class ToolButton:NSButton {
    var quiet=false {didSet {needsDisplay=true}}
    var primary=false {didSet {needsDisplay=true}}
    var selected=false {didSet {needsDisplay=true}}
    override init(frame:NSRect) {super.init(frame:frame);isBordered=false;font = .systemFont(ofSize:11);focusRingType = .none}
    required init?(coder:NSCoder) {fatalError("不支持归档初始化")}
    override var wantsUpdateLayer:Bool {false}
    override var intrinsicContentSize:NSSize {NSSize(width:max(28,(title as NSString).size(withAttributes:[.font:font!]).width+22),height:30)}
    override func draw(_ dirtyRect:NSRect) {
        let rect=bounds.insetBy(dx:0.5,dy:0.5);let shape=NSBezierPath(roundedRect:rect,xRadius:7,yRadius:7)
        let color = selected ? ToolUI.selected : primary ? Theme.accent.withAlphaComponent(0.14) : NSColor.white.withAlphaComponent(0.38)
        if !quiet || selected || isHighlighted {(isHighlighted ? Theme.accent.withAlphaComponent(0.22) : color).setFill();shape.fill()}
        if !quiet {(primary || selected ? Theme.accent.withAlphaComponent(0.28) : ToolUI.border).setStroke();shape.lineWidth=1;shape.stroke()}
        let attributes:[NSAttributedString.Key:Any]=[.font:font!,.foregroundColor:(primary || selected ? Theme.accent : Theme.secondary).withAlphaComponent(isEnabled ? 1:0.4)];let size=(title as NSString).size(withAttributes:attributes);(title as NSString).draw(at:NSPoint(x:(bounds.width-size.width)/2,y:(bounds.height-size.height)/2),withAttributes:attributes)
    }
}

@MainActor final class ToolRowView:NSTableRowView {
    override func drawSelection(in dirtyRect:NSRect) { ToolUI.selected.setFill();NSBezierPath(roundedRect:bounds.insetBy(dx:3,dy:2),xRadius:8,yRadius:8).fill() }
    override var interiorBackgroundStyle:NSView.BackgroundStyle {.normal}
}

@MainActor final class EditorGutterView:NSRulerView {
    private weak var textView:NSTextView?
    init(textView:NSTextView,scrollView:NSScrollView) {self.textView=textView;super.init(scrollView:scrollView,orientation:.verticalRuler);clientView=textView;ruleThickness=52;NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSText.didChangeNotification,object:textView);NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSView.boundsDidChangeNotification,object:scrollView.contentView);scrollView.contentView.postsBoundsChangedNotifications=true}
    required init(coder:NSCoder) {fatalError("不支持归档初始化")}
    @objc private func refresh() {needsDisplay=true}
    override func draw(_ dirtyRect:NSRect) { drawHashMarksAndLabels(in:dirtyRect) }
    override func drawHashMarksAndLabels(in rect:NSRect) {
        guard let text=textView,let layout=text.layoutManager,let container=text.textContainer else{return};let string=text.string as NSString;var start=0,line=1
        while start <= string.length {
            let y:CGFloat
            if start < string.length {let glyph=layout.glyphIndexForCharacter(at:start);y=layout.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil).minY+text.textContainerInset.height-(scrollView?.contentView.bounds.minY ?? 0)} else {y=layout.usedRect(for:container).maxY+text.textContainerInset.height-(scrollView?.contentView.bounds.minY ?? 0)}
            if y > rect.maxY {break};if y+20 >= rect.minY {let number="\(line)" as NSString;let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedSystemFont(ofSize:12,weight:.regular),.foregroundColor:Theme.secondary.withAlphaComponent(0.7)];let width=number.size(withAttributes:attrs).width;number.draw(at:NSPoint(x:39-width,y:y+2),withAttributes:attrs)}
            if start == string.length {break};start=NSMaxRange(string.lineRange(for:NSRange(location:start,length:0)));if start == string.length && !text.string.hasSuffix("\n") {break};line+=1
        }
    }
    deinit {NotificationCenter.default.removeObserver(self)}
}

@MainActor final class ToolToggleButton:NSButton {
    override init(frame:NSRect) {super.init(frame:frame);isBordered=false;setButtonType(.toggle);title="";focusRingType = .none}
    required init?(coder:NSCoder) {fatalError("不支持归档初始化")}
    override var wantsUpdateLayer:Bool {false}
    override var intrinsicContentSize:NSSize {NSSize(width:28,height:17)}
    override func draw(_ rect:NSRect) {
        let track=NSRect(x:(bounds.width-28)/2,y:(bounds.height-17)/2,width:28,height:17)
        (state == .on ? Theme.accent : Theme.secondary.withAlphaComponent(0.24)).setFill();NSBezierPath(roundedRect:track,xRadius:8.5,yRadius:8.5).fill()
        NSColor.white.setFill();NSBezierPath(ovalIn:NSRect(x:track.minX+(state == .on ? 13:2),y:track.minY+2,width:13,height:13)).fill()
    }
}

@MainActor final class ToolThumbnailView:NSImageView {
    override func draw(_ dirtyRect:NSRect) {
        ToolUI.wash.setFill()
        for row in 0..<Int(ceil(bounds.height/8)) {for column in 0..<Int(ceil(bounds.width/8)) where (row+column)%2 == 0 {NSRect(x:CGFloat(column*8),y:CGFloat(row*8),width:8,height:8).fill()}}
        super.draw(dirtyRect)
    }
}
