import AppKit
import CoreImage
import CoreText
import QingboxCore

@MainActor final class CapturePanel: NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    init(frame:CGRect) {
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.canJoinAllApplications,.stationary,.ignoresCycle]
        animationBehavior = .none;isFloatingPanel=true;becomesKeyOnlyIfNeeded=false
        level = .screenSaver
        isReleasedWhenClosed=false;backgroundColor = .clear;isOpaque=false;hasShadow=false;hidesOnDeactivate=false
    }
}
enum CaptureTool:String,CaseIterable {case select="选区",rectangle="矩形",line="直线",wave="波浪",arrow="箭头",pen="画笔",text="文字",step="步骤",blur="模糊",cover="遮盖"}
@MainActor struct CaptureAnnotation {
    var tool:CaptureTool, points:[CGPoint], color:NSColor, width:CGFloat, text:String=""
}
@MainActor final class ScreenshotCanvasView:NSView,NSTextFieldDelegate {
    var image:CGImage?
    var selection=CGRect.zero
    var selectionNotice: String? { didSet { needsDisplay = true } }
    var windows:[CGRect]=[]
    var onAction:((String,ScreenshotCanvasView)->Void)?
    var recording=false
    var shell=false
    var systemAudio=false,microphone=false,clicks=true
    var onPreference:((String,Bool)->Void)?
    private(set) var history=CaptureAnnotationHistory()
    var tool=CaptureTool.select
    private var selectedAnnotation:Int?
    private var annotationOrigin:CaptureAnnotation?
    private var annotationDraft:[CaptureAnnotation]?
    private var editor:NSTextField?
    private var editorOrigin=CGPoint.zero
    private var blurContext:CIContext?
    private var draft:CaptureAnnotation?
    private var color=CaptureVisual.colors[0]
    private var width:CGFloat=4
    private var start=CGPoint.zero,original=CGRect.zero
    private var handle:CaptureHandle?
    private var moving=false
    private var hover=CGRect.zero
    private var controls:NSStackView?
    private var styleControls:NSStackView?
    private(set) var tooltipView:CaptureTooltipView?
    private weak var hoveredButton:CaptureToolbarButton?
    private var tracking:NSTrackingArea?
    override var acceptsFirstResponder:Bool {true}
    init(image:CGImage,frame:CGRect,recording:Bool) {self.image=image;self.recording=recording;super.init(frame:frame);wantsLayer=true}
    required init?(coder:NSCoder){fatalError("不支持从归档创建截图视图")}
    override func updateTrackingAreas() {super.updateTrackingAreas();if let tracking {removeTrackingArea(tracking)};tracking=NSTrackingArea(rect:bounds,options:[.activeAlways,.mouseMoved,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(tracking!)}
    func releaseResources() {editor?.delegate=nil;editor?.removeFromSuperview();editor=nil;blurContext?.clearCaches();blurContext=nil;annotationDraft=nil;image=nil;history.clear();draft=nil;hideTooltip();tooltipView?.removeFromSuperview();tooltipView=nil;controls?.removeFromSuperview();controls=nil;styleControls?.removeFromSuperview();styleControls=nil;onAction=nil;onPreference=nil;if let tracking {removeTrackingArea(tracking)};tracking=nil;needsDisplay=true}
    override func draw(_ dirtyRect:NSRect) {
        guard let image else {return}
        NSImage(cgImage:image,size:bounds.size).draw(in:bounds)
        let shown=selection.isEmpty ? hover:selection
        NSColor.black.withAlphaComponent(0.28).setFill();let shade=NSBezierPath(rect:bounds)
        if !shown.isEmpty {shade.appendRect(shown)}
        shade.windingRule = .evenOdd;shade.fill()
        let border=recording ? CaptureVisual.record:CaptureVisual.selection
        if !shown.isEmpty {
            border.setStroke();let outline=NSBezierPath(roundedRect:shown,xRadius:6,yRadius:6);outline.lineWidth=selection.isEmpty || recording ? 2:1;outline.stroke()
            if selection.isEmpty {border.withAlphaComponent(0.08).setFill();NSBezierPath(roundedRect:shown,xRadius:6,yRadius:6).fill()}
            if !selection.isEmpty {for point in handles().map(\.1) {let box=CGRect(x:point.x-5,y:point.y-5,width:10,height:10);NSColor.white.setFill();box.fill();border.setStroke();NSBezierPath(rect:box).stroke()}}
            let scale=CGFloat(image.width)/bounds.width,text="\(Int(shown.width*scale)) × \(Int(shown.height*scale))"
            let attributes:[NSAttributedString.Key:Any]=[.foregroundColor:NSColor.white,.font:NSFont.systemFont(ofSize:12)]
            let size=text.size(withAttributes:attributes),box=CGRect(x:shown.minX,y:min(bounds.maxY-size.height-12,shown.maxY+6),width:size.width+16,height:size.height+8)
            NSColor.black.withAlphaComponent(0.7).setFill();NSBezierPath(roundedRect:box,xRadius:4,yRadius:4).fill();text.draw(at:CGPoint(x:box.minX+8,y:box.minY+4),withAttributes:attributes)
        }
        let hint=selectionNotice ?? (selection.isEmpty ? "单击选择窗口 · 拖动框选区域 · Esc 取消":recording ? "选择声音后开始录制 · Esc 取消":"按住 ⇧ 吸附角度 · ⌘Z 撤销 · 回车复制")
        let hintAttributes:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:13),.foregroundColor:NSColor.white]
        let hintSize=hint.size(withAttributes:hintAttributes),hintBox=CGRect(x:(bounds.width-hintSize.width-28)/2,y:bounds.height-24-hintSize.height-16,width:hintSize.width+28,height:hintSize.height+16)
        NSColor.black.withAlphaComponent(0.55).setFill();NSBezierPath(roundedRect:hintBox,xRadius:8,yRadius:8).fill();hint.draw(at:CGPoint(x:hintBox.minX+14,y:hintBox.minY+8),withAttributes:hintAttributes)
        NSGraphicsContext.saveGraphicsState();NSBezierPath(rect:selection).addClip()
        for (index,var item) in (annotationDraft ?? history.items).enumerated() {if item.tool == .step {item.text=String(history.stepNumber(at:index))};paint(item)};if let draft {paint(draft)}
        if let selectedAnnotation,history.items.indices.contains(selectedAnnotation) {NSColor.systemBlue.setStroke();NSBezierPath(rect:(annotationDraft ?? history.items)[selectedAnnotation].bounds.insetBy(dx:-5,dy:-5)).stroke()};NSGraphicsContext.restoreGraphicsState()
    }
    private func handles()->[(CaptureHandle,CGPoint)] {[(.northWest,CGPoint(x:selection.minX,y:selection.maxY)),(.north,CGPoint(x:selection.midX,y:selection.maxY)),(.northEast,CGPoint(x:selection.maxX,y:selection.maxY)),(.east,CGPoint(x:selection.maxX,y:selection.midY)),(.southEast,CGPoint(x:selection.maxX,y:selection.minY)),(.south,CGPoint(x:selection.midX,y:selection.minY)),(.southWest,CGPoint(x:selection.minX,y:selection.minY)),(.west,CGPoint(x:selection.minX,y:selection.midY))]}
    override func mouseMoved(with event:NSEvent) {
        guard selection.isEmpty else {return};let p=convert(event.locationInWindow,from:nil)
        draft=nil;hover=windows.first(where:{$0.contains(p)}) ?? bounds;needsDisplay=true
    }
    override func mouseDown(with event:NSEvent) {
        selectionNotice = nil
        commitText();window?.makeFirstResponder(self);start=convert(event.locationInWindow,from:nil);original=selection
        controls?.isHidden=true;styleControls?.isHidden=true;hideTooltip()
        selectedAnnotation=history.items.indices.reversed().first {history.items[$0].hit(start)}
        if let selectedAnnotation {
            annotationOrigin=history.items[selectedAnnotation];color=history.items[selectedAnnotation].color;width=history.items[selectedAnnotation].width;annotationDraft=history.items;needsDisplay=true;return
        }
        if tool == .select {
            handle=handles().first(where:{hypot($0.1.x-start.x,$0.1.y-start.y)<9})?.0
            moving=handle==nil && selection.contains(start)
        } else {
            guard selection.contains(start) else {return}
            var text=""
            if tool == .text {beginText(at:start);return}
            if tool == .step {text=String(history.items.filter{$0.tool == .step}.count+1)}
            draft=CaptureAnnotation(tool:tool,points:[start,start],color:color,width:width,text:text)
        }
    }
    override func mouseDragged(with event:NSEvent) {
        var p=convert(event.locationInWindow,from:nil)
        if event.modifierFlags.contains(.shift),[.line,.wave,.arrow].contains(tool) {p=CaptureAnnotation.snapped(p,from:start)}
        let delta=CGPoint(x:p.x-start.x,y:p.y-start.y)
        if let selectedAnnotation,let annotationOrigin {annotationDraft?[selectedAnnotation]=annotationOrigin.translated(delta);needsDisplay=true;return}
        if tool == .select {
            if let handle {selection=CaptureGeometry.resize(original,handle:handle,delta:delta,bounds:bounds)}
            else if moving {selection=original.offsetBy(dx:min(bounds.maxX-original.maxX,max(bounds.minX-original.minX,delta.x)),dy:min(bounds.maxY-original.maxY,max(bounds.minY-original.minY,delta.y)))}
            else {selection=CGRect(x:min(start.x,p.x),y:min(start.y,p.y),width:abs(p.x-start.x),height:abs(p.y-start.y)).intersection(bounds)}
        } else if draft != nil {if tool == .pen {draft?.points.append(p)} else {draft?.points[1]=p}}
        needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {
        let end=convert(event.locationInWindow,from:nil)
        if hypot(end.x-start.x,end.y-start.y)>0.1 {mouseDragged(with:event)}
        if let annotationDraft,annotationOrigin != nil {history.commit(annotationDraft);self.annotationDraft=nil;annotationOrigin=nil;showControls();needsDisplay=true;return}
        if tool == .select && selection.width<3 && selection.height<3 {
            let p=convert(event.locationInWindow,from:nil);selection=windows.first(where:{$0.contains(p)}) ?? bounds
        }
        if let draft {history.append(draft);self.draft=nil}
        handle=nil;moving=false;showControls();needsDisplay=true
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode==53,editor != nil {cancelText();return}
        if [51,117].contains(event.keyCode),let selectedAnnotation {history.remove(at:selectedAnnotation);self.selectedAnnotation=nil;if !selection.isEmpty {showControls()};needsDisplay=true;return}
        if event.keyCode==53 {onAction?("取消",self);return}
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers {case "z": selectedAnnotation=nil;if event.modifierFlags.contains(.shift){history.redo()}else{history.undo()};if !selection.isEmpty {showControls()};needsDisplay=true
            case "c":onAction?("复制",self)
            case "s":onAction?("保存",self)
            default:super.keyDown(with:event)}
        } else if event.keyCode==36 {onAction?(recording ? "开始录制":"复制",self)}else {super.keyDown(with:event)}
    }
    private func beginText(at point:CGPoint) {
        editorOrigin=point
        let field=NSTextField(frame:CGRect(x:point.x,y:point.y-4,width:min(320,selection.maxX-point.x),height:32))
        field.isBordered=false;field.drawsBackground=false;field.wantsLayer=true;field.layer?.borderColor=CaptureVisual.selection.cgColor;field.layer?.borderWidth=1;field.font = .systemFont(ofSize:16+width*2);field.textColor=color;field.delegate=self;field.focusRingType = .none
        addSubview(field);editor=field;window?.makeFirstResponder(field)
    }
    private func commitText() {
        guard let editor else{return};let text=editor.stringValue
        if !text.isEmpty {history.append(CaptureAnnotation(tool:.text,points:[editorOrigin],color:color,width:width,text:text))}
        cancelText();needsDisplay=true
    }
    private func cancelText(){editor?.delegate=nil;editor?.removeFromSuperview();editor=nil;window?.makeFirstResponder(self);showControls()}
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector)->Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {commitText();return true}
        if selector == #selector(NSResponder.cancelOperation(_:)) {cancelText();return true};return false
    }
    private func showControls() {
        let hoveredTitle=hoveredButton?.title
        let hoveredInStyle=hoveredButton?.superview === styleControls
        hideTooltip()
        controls?.removeFromSuperview();styleControls?.removeFromSuperview();styleControls=nil
        guard !selection.isEmpty else{return}
        var views:[NSView]=[]
        func attachHover(_ button:CaptureToolbarButton)->CaptureToolbarButton {
            button.onHoverChange={ [weak self] target,entered in self?.handleButtonHover(target,entered:entered) }
            return button
        }
        func button(_ title:String,_ symbol:String,caption:String?=nil,tip:String?=nil,shortcut:String?=nil,accessibilityLabel:String?=nil,width:CGFloat=31)->CaptureToolbarButton {
            attachHover(CaptureVisual.button(title,symbol:symbol,caption:caption,tip:tip,shortcut:shortcut,accessibilityLabel:accessibilityLabel,width:width,target:self,action:#selector(action(_:))))
        }
        if recording {
            for (title,symbol,value,width) in [("系统声音","speaker.wave.2",systemAudio,96.0),("麦克风","mic",microphone,83.0),("点击圆圈","target",clicks,96.0)] {
                let b=button(title,symbol,caption:title,tip:"\(title)：\(value ? "已开启":"未开启")",width:width);b.setButtonType(.pushOnPushOff);b.state=value ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator());views.append(button("取消","xmark",tip:"取消录屏",shortcut:"Esc"))
            let begin=button("开始录制","record.circle.fill",caption:"开始录制",tip:"开始录制",shortcut:"回车",width:104);begin.actionColor=CaptureVisual.recordAction;views.append(begin)
        } else {
            let tools:[(CaptureTool,String,String)]=[
                (.rectangle,"rectangle","矩形"),
                (.line,tool == .wave ? "waveform.path":"line.diagonal",tool == .wave ? "波浪线 · 按住 ⇧ 吸附角度":"直线 / 波浪线 · 按住 ⇧ 吸附角度"),
                (.arrow,"arrow.up.right","箭头 · 按住 ⇧ 吸附角度"),
                (.pen,"scribble","画笔"),
                (.text,"textformat","文字"),
                (.step,"1.circle","步骤序号"),
                (.blur,"checkerboard.rectangle","模糊马赛克"),
                (.cover,"rectangle.fill","实色遮盖")
            ]
            for (index,item) in tools.enumerated() {
                let title=item.0.rawValue
                let b=attachHover(CaptureVisual.button(title,symbol:item.1,tip:item.2,accessibilityLabel:title,width:31,target:self,action:#selector(chooseTool(_:))));b.tag=index
                b.state=tool==item.0 || (item.0 == .line && tool == .wave) ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator())
            let undoButton=button("撤销","arrow.uturn.backward",tip:"撤销",shortcut:"⌘Z")
            undoButton.isEnabled=history.canUndo
            let redoButton=button("重做","arrow.uturn.forward",tip:"重做",shortcut:"⌘⇧Z")
            redoButton.isEnabled=history.canRedo
            views += [undoButton,redoButton]
            views.append(CaptureVisual.separator())
            let frameTip=shell ? "窗口外壳：已开启 · 复制或保存时添加":"窗口外壳：未开启 · 复制或保存时添加"
            let frame=button("外壳","macwindow",tip:frameTip,accessibilityLabel:"窗口外壳",width:31)
            frame.setButtonType(.pushOnPushOff);frame.state=shell ? .on:.off
            let longEnabled=history.items.isEmpty
            let long=button("长截图","rectangle.expand.vertical",tip:longEnabled ? "长截图 · 滚动自动拼接":"撤销标注后可使用长截图",accessibilityLabel:"长截图",width:31)
            long.isEnabled=longEnabled
            let pin=button("贴图","pin",tip:"贴图 · 钉在屏幕上",accessibilityLabel:"贴图",width:31)
            views += [frame,long,pin]
            views.append(CaptureVisual.separator())
            let cancel=button("取消","xmark",tip:"取消",shortcut:"Esc",width:31)
            let save=button("保存","arrow.down.to.line",tip:"保存",shortcut:"⌘S",width:31)
            let done=button("复制","doc.on.doc",tip:"复制到剪贴板",shortcut:"回车 / ⌘C",accessibilityLabel:"复制",width:34);done.actionColor=CaptureVisual.accent
            views += [cancel,save,done]
        }
        let stack=CaptureVisual.bar(views),size=stack.fittingSize
        let y=selection.minY>=54 ? selection.minY-46:bounds.height-selection.maxY>=54 ? selection.maxY+8:max(8,min(bounds.height-46,selection.minY+8))
        let maxX=max(8,bounds.width-size.width-8)
        stack.frame=CGRect(x:max(8,min(maxX,selection.maxX-size.width)),y:y,width:size.width,height:38)
        addSubview(stack);controls=stack
        if !recording && (tool != .select || selectedAnnotation != nil) {showStyleControls(below:stack)}
        if let hoveredTitle {
            let container=hoveredInStyle ? styleControls:controls
            if let matched=container?.arrangedSubviews.compactMap({$0 as? CaptureToolbarButton}).first(where:{$0.title == hoveredTitle}) {
                layoutSubtreeIfNeeded()
                hoveredButton=matched
                showTooltip(for:matched)
            }
        }
    }
    private func showStyleControls(below toolbar:NSView) {
        let styleTool=selectedAnnotation.flatMap {history.items.indices.contains($0) ? history.items[$0].tool:nil} ?? tool
        var views:[NSView]=[]
        func attachHover(_ button:CaptureToolbarButton)->CaptureToolbarButton {
            button.onHoverChange={ [weak self] target,entered in self?.handleButtonHover(target,entered:entered) }
            return button
        }
        if styleTool != .blur {
            for (index,color) in CaptureVisual.colors.enumerated() {
                let name=CaptureVisual.colorNames[index]
                let b=attachHover(CaptureVisual.button(name,tip:"颜色：\(name)",accessibilityLabel:"颜色 \(name)",width:24,target:self,action:#selector(chooseColor(_:))));b.swatch=color;b.tag=index;b.state=self.color==color ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator())
        }
        let sizePrefix=styleTool == .text ? "字号":styleTool == .blur ? "模糊":"粗细"
        for (index,size) in [2.0,4.0,6.0].enumerated() {
            let label=["细","中","粗"][index]
            let b=attachHover(CaptureVisual.button(label,tip:"\(sizePrefix)：\(label)",accessibilityLabel:"\(sizePrefix)：\(label)",width:26,target:self,action:#selector(chooseWidth(_:))));b.dotSize=CGFloat(4+index*4);b.tag=index;b.state=width==size ? .on:.off;views.append(b)
        }
        if [.line,.wave].contains(styleTool) {
            views.append(CaptureVisual.separator())
            for (index,symbol) in ["line.diagonal","waveform.path"].enumerated() {
                let name=index==0 ? "直线":"波浪线"
                let b=attachHover(CaptureVisual.button(name,symbol:symbol,tip:name,accessibilityLabel:name,width:28,target:self,action:#selector(chooseLine(_:))));b.tag=index;b.state=(tool == .wave)==(index==1) ? .on:.off;views.append(b)
            }
        }
        let style=CaptureVisual.bar(views,height:34,radius:8),size=style.fittingSize
        let styleX=max(8,min(max(8,bounds.width-size.width-8),toolbar.frame.minX))
        let styleY=toolbar.frame.minY>=48 ? toolbar.frame.minY-40:min(bounds.height-42,toolbar.frame.maxY+6)
        style.frame=CGRect(x:styleX,y:styleY,width:size.width,height:34)
        addSubview(style);styleControls=style
    }
    private func handleButtonHover(_ button:CaptureToolbarButton,entered:Bool) {
        if !entered {
            if hoveredButton === button {hideTooltip()}
            return
        }
        hoveredButton=button
        showTooltip(for:button)
    }
    private func hideTooltip() {
        hoveredButton=nil
        tooltipView?.isHidden=true
    }
    private func showTooltip(for button:CaptureToolbarButton) {
        guard !button.tipTitle.isEmpty,button.superview != nil else {hideTooltip();return}
        let tip:CaptureTooltipView
        if let existing=tooltipView {
            tip=existing
        } else {
            let created=CaptureTooltipView(frame:.zero)
            tooltipView=created
            tip=created
        }
        tip.update(title:button.tipTitle,shortcut:button.shortcutHint)
        let tipSize=tip.preferredSize()
        let buttonRect=convert(button.bounds,from:button)
        let maxX=max(8,bounds.width-tipSize.width-8)
        let x=max(8,min(maxX,buttonRect.midX-tipSize.width/2))
        let barFrame=button.superview?.frame ?? buttonRect
        let siblingFrame:CGRect?=(button.superview === controls)
            ? styleControls.flatMap {$0.isHidden ? nil:$0.frame}
            : controls.flatMap {$0.isHidden ? nil:$0.frame}
        let aboveY=barFrame.maxY+6
        let belowY=barFrame.minY-tipSize.height-6
        func fits(_ y:CGFloat)->Bool {
            guard y >= 8 && y+tipSize.height <= bounds.height-8 else {return false}
            if let sibling=siblingFrame {
                let candidate=CGRect(x:x,y:y,width:tipSize.width,height:tipSize.height)
                if candidate.intersects(sibling.insetBy(dx:-2,dy:-2)) {return false}
            }
            return true
        }
        let y:CGFloat
        if button.superview === styleControls,let controls,barFrame.maxY <= controls.frame.minY {
            if fits(belowY) {y=belowY}
            else if fits(controls.frame.maxY+6) {y=controls.frame.maxY+6}
            else {y=max(8,min(bounds.height-tipSize.height-8,aboveY))}
        } else if fits(aboveY) {
            y=aboveY
        } else if fits(belowY) {
            y=belowY
        } else if let sibling=siblingFrame {
            let overSibling=sibling.maxY+6
            let underSibling=sibling.minY-tipSize.height-6
            y=overSibling+tipSize.height <= bounds.height-8 ? overSibling:max(8,underSibling)
        } else {
            y=max(8,min(bounds.height-tipSize.height-8,aboveY))
        }
        tip.frame=CGRect(x:x.rounded(.toNearestOrAwayFromZero),y:y.rounded(.toNearestOrAwayFromZero),width:tipSize.width,height:tipSize.height)
        if tip.superview !== self {addSubview(tip)}
        else {addSubview(tip,positioned:.above,relativeTo:nil)}
        tip.isHidden=false
    }
    @objc private func chooseTool(_ sender:NSButton) {
        commitText();selectedAnnotation=nil
        let selected:[CaptureTool]=[.rectangle,.line,.arrow,.pen,.text,.step,.blur,.cover]
        let next=selected[sender.tag];tool=tool==next || (next == .line && tool == .wave) ? .select:next
        showControls();needsDisplay=true
    }
    @objc private func chooseColor(_ sender:NSButton){color=CaptureVisual.colors[sender.tag];applySelectedStyle();showControls()}
    @objc private func chooseWidth(_ sender:NSButton){width=[2,4,6][sender.tag];applySelectedStyle();showControls()}
    @objc private func chooseLine(_ sender:NSButton){
        let next:CaptureTool=sender.tag==0 ? .line:.wave
        if let selectedAnnotation,history.items.indices.contains(selectedAnnotation) {var items=history.items;items[selectedAnnotation].tool=next;history.commit(items);needsDisplay=true}
        else {tool=next};showControls()
    }
    private func applySelectedStyle() {
        if let selectedAnnotation,history.items.indices.contains(selectedAnnotation) {var next=history.items;next[selectedAnnotation].color=color;next[selectedAnnotation].width=width;history.commit(next)}
        needsDisplay=true
    }
    @objc private func action(_ sender:NSButton) {
        switch sender.title {case "撤销":history.undo();needsDisplay=true
        case "重做":history.redo();needsDisplay=true
        case "外壳":shell=sender.state == .on;onPreference?("shell",shell)
        case "系统声音":systemAudio=sender.state == .on;onPreference?("systemAudio",systemAudio)
        case "麦克风":microphone=sender.state == .on;onPreference?("microphone",microphone)
        case "点击圆圈":clicks=sender.state == .on;onPreference?("showClicks",clicks)
        default:onAction?(sender.title,self);return}
        showControls()
    }
    private func paint(_ a:CaptureAnnotation) {
        guard let first=a.points.first,let last=a.points.last else{return}
        a.color.setStroke();a.color.setFill();let path=NSBezierPath();path.lineWidth=a.width;path.lineCapStyle = .round;path.lineJoinStyle = .round
        let r=CGRect(x:min(first.x,last.x),y:min(first.y,last.y),width:abs(first.x-last.x),height:abs(first.y-last.y))
        switch a.tool {
        case .rectangle:NSBezierPath(rect:r).withWidth(a.width).stroke()
        case .cover:r.fill()
        case .blur:
            guard let image,let ctx=NSGraphicsContext.current?.cgContext else{return}
            let scale=CGFloat(image.width)/bounds.width
            let area=CaptureGeometry.pixelRect(r,screen:bounds,pixels:CGSize(width:image.width,height:image.height))
            guard area.width>0,area.height>0,let crop=image.cropping(to:area) else{return}
            if blurContext==nil {blurContext=CIContext(options:[.cacheIntermediates:false])}
            let ci=CIImage(cgImage:crop).clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:max(6,a.width*3)*scale])
            guard let blurred=blurContext?.createCGImage(ci,from:CGRect(x:0,y:0,width:crop.width,height:crop.height)) else{return}
            ctx.saveGState();ctx.clip(to:r);ctx.draw(blurred,in:r);ctx.restoreGState()
        case .text:a.text.draw(at:first,withAttributes:[.font:NSFont.systemFont(ofSize:16+a.width*2),.foregroundColor:a.color])
        case .step:
            let circle=StepBadgeLayout.circleRect(centeredAt:first);NSBezierPath(ovalIn:circle).fill()
            if let ctx=NSGraphicsContext.current?.cgContext,let badge=StepBadgeLayout.make(text:a.text,center:first) {
                badge.draw(in:ctx,isFlipped:NSGraphicsContext.current?.isFlipped ?? false)
            }
        case .wave:
            let dx=last.x-first.x,dy=last.y-first.y,length=max(1,hypot(dx,dy));path.move(to:first)
            for i in 1...max(1,Int(length)) {let t=CGFloat(i)/length,offset=sin(t*length/4)*3;path.line(to:CGPoint(x:first.x+dx*t-dy/length*offset,y:first.y+dy*t+dx/length*offset))};path.stroke()
        case .arrow:
            path.move(to:first);path.line(to:last);let angle=atan2(last.y-first.y,last.x-first.x),size=max(12,a.width*4)
            for side:CGFloat in [-1,1] {path.move(to:last);path.line(to:CGPoint(x:last.x-size*cos(angle+side*0.5),y:last.y-size*sin(angle+side*0.5)))};path.stroke()
        case .pen:path.move(to:first);for p in a.points.dropFirst(){path.line(to:p)};path.stroke()
        case .line:path.move(to:first);path.line(to:last);path.stroke()
        case .select:break
        }
    }
    func export(includeShell:Bool=true)->CGImage? {
        commitText();guard let image,!selection.isEmpty else{return nil}
        let scale=CGFloat(image.width)/bounds.width, crop=CaptureGeometry.pixelRect(selection,screen:bounds,pixels:CGSize(width:image.width,height:image.height))
        guard let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        context.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));context.scaleBy(x:scale,y:scale)
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:context,flipped:false)
        for (index,var item) in history.items.enumerated() {if item.tool == .step {item.text=String(history.stepNumber(at:index))};paint(item)};NSGraphicsContext.restoreGraphicsState()
        guard let result=context.makeImage()?.cropping(to:crop) else{return nil}
        return includeShell && shell ? CaptureExport.withShell(result,scale:scale):result
    }
    func pinFrame(for exported:CGImage,on screenFrame:CGRect)->CGRect {
        guard let image,bounds.width>0,bounds.height>0 else{return selection.offsetBy(dx:screenFrame.minX,dy:screenFrame.minY)}
        let sx=CGFloat(image.width)/bounds.width,sy=CGFloat(image.height)/bounds.height
        let full=CGRect(x:0,y:0,width:image.width,height:image.height)
        let crop=CaptureGeometry.pixelRect(selection,screen:bounds,pixels:full.size).intersection(full)
        return CGRect(x:screenFrame.minX+crop.minX/sx,y:screenFrame.minY+bounds.height-crop.maxY/sy,width:CGFloat(exported.width)/sx,height:CGFloat(exported.height)/sy)
    }
}
private extension NSBezierPath {func withWidth(_ value:CGFloat)->NSBezierPath {lineWidth=value;return self}}
@MainActor struct StepBadgeLayout {
    static let diameter:CGFloat=26
    static let radius:CGFloat=diameter/2
    static let maxCornerRadius:CGFloat=10
    static let maxContentWidth:CGFloat=19
    static let minimumFontSize:CGFloat=6
    let text:String
    let center:CGPoint
    let fontSize:CGFloat
    let glyphBounds:CGRect
    let textOrigin:CGPoint
    let visualRect:CGRect
    let line:CTLine
    static func circleRect(centeredAt center:CGPoint)->CGRect {
        CGRect(x:center.x-radius,y:center.y-radius,width:diameter,height:diameter)
    }
    static func baseFontSize(for text:String)->CGFloat {
        switch text.count {
        case ...1: return 13.5
        case 2: return 12
        default: return 9.5
        }
    }
    static func make(text:String,center:CGPoint)->StepBadgeLayout? {
        guard !text.isEmpty else {return nil}
        var (fontSize,line,glyphBounds)=measure(text:text,fontSize:baseFontSize(for:text))
        if !glyphBounds.isEmpty {
            let cornerRadius=hypot(glyphBounds.width/2,glyphBounds.height/2)
            let cornerScale=cornerRadius>maxCornerRadius ? maxCornerRadius/cornerRadius : 1
            let widthScale=glyphBounds.width>maxContentWidth ? maxContentWidth/glyphBounds.width : 1
            let scale=min(cornerScale,widthScale)
            if scale<1 {
                let fitted=max(minimumFontSize,(fontSize*scale*2).rounded(.down)/2)
                (fontSize,line,glyphBounds)=measure(text:text,fontSize:fitted)
            }
        }
        let textOrigin=CGPoint(x:center.x-glyphBounds.midX,y:center.y-glyphBounds.midY)
        let visualRect=glyphBounds.offsetBy(dx:textOrigin.x,dy:textOrigin.y)
        return StepBadgeLayout(text:text,center:center,fontSize:fontSize,glyphBounds:glyphBounds,textOrigin:textOrigin,visualRect:visualRect,line:line)
    }
    private static func measure(text:String,fontSize:CGFloat)->(CGFloat,CTLine,CGRect) {
        let font=NSFont.boldSystemFont(ofSize:fontSize)
        let attributes:[NSAttributedString.Key:Any]=[
            .font:font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):NSColor.white.cgColor
        ]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attributes))
        var bounds=CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
        if bounds.isEmpty {bounds=CTLineGetBoundsWithOptions(line,[])}
        return (fontSize,line,bounds)
    }
    func draw(in context:CGContext,isFlipped:Bool=false) {
        context.saveGState()
        if isFlipped {
            context.translateBy(x:center.x,y:center.y)
            context.scaleBy(x:1,y:-1)
            context.translateBy(x:-center.x,y:-center.y)
        }
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(false)
        context.textMatrix = .identity
        context.textPosition=textOrigin
        CTLineDraw(line,context)
        context.restoreGState()
    }
}
@MainActor enum CaptureExport {
    static func png(_ image:CGImage)->Data? {NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])}
    static func copy(_ image:CGImage) {guard let data=png(image) else{return};NSPasteboard.general.clearContents();NSPasteboard.general.setData(data,forType:.png)}
    static func save(_ image:CGImage,window:NSWindow?,done:@escaping(Bool)->Void) {
        let panel=NSSavePanel();panel.allowedContentTypes=[.png];panel.nameFieldStringValue="轻匣截图-\(Int(Date().timeIntervalSince1970)).png"
        let finish:(NSApplication.ModalResponse)->Void={response in guard response == .OK,let url=panel.url,let data=png(image) else {done(false);return};do {try data.write(to:url,options:.atomic);done(true)} catch {let alert=NSAlert(error:error);alert.messageText="截图保存失败";if let window{alert.window.level=NSWindow.Level(rawValue:window.level.rawValue+1);alert.beginSheetModal(for:window){_ in done(false)}}else{alert.runModal();done(false)}}}
        if let window {panel.level=NSWindow.Level(rawValue:window.level.rawValue+1);panel.beginSheetModal(for:window,completionHandler:finish)}else{panel.begin(completionHandler:finish)}
    }
    static func withShell(_ image:CGImage,scale:CGFloat=1)->CGImage? {
        let pad=Int((18*scale).rounded()),bar=max(1,Int((28*scale).rounded())),contentWidth=max(image.width,Int((80*scale).rounded()))
        let w=contentWidth+pad*2,h=image.height+bar+pad*2
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        let frame=CGRect(x:pad,y:pad,width:contentWidth,height:image.height+bar)
        let path=CGPath(roundedRect:frame,cornerWidth:8*scale,cornerHeight:8*scale,transform:nil)
        ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:-4*scale),blur:12*scale,color:NSColor(calibratedRed:24/255,green:27/255,blue:24/255,alpha:0.14).cgColor);ctx.addPath(path);ctx.setFillColor(NSColor.white.cgColor);ctx.fillPath();ctx.restoreGState()
        ctx.saveGState();ctx.addPath(path);ctx.clip()
        let title=CGRect(x:pad,y:pad+image.height,width:contentWidth,height:bar)
        let colors=[NSColor(calibratedWhite:243/255,alpha:1).cgColor,NSColor(calibratedWhite:250/255,alpha:1).cgColor] as CFArray
        if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,1]) {ctx.saveGState();ctx.clip(to:title);ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:title.minY),end:CGPoint(x:0,y:title.maxY),options:[]);ctx.restoreGState()}
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.06).cgColor);ctx.fill(CGRect(x:title.minX,y:title.minY,width:title.width,height:scale*0.5))
        for (i,color) in [NSColor(calibratedRed:1,green:95/255,blue:87/255,alpha:1),NSColor(calibratedRed:254/255,green:188/255,blue:46/255,alpha:1),NSColor(calibratedRed:40/255,green:200/255,blue:64/255,alpha:1)].enumerated() {
            ctx.setFillColor(color.cgColor);ctx.fillEllipse(in:CGRect(x:CGFloat(pad)+(10+CGFloat(i)*18)*scale,y:title.midY-5*scale,width:10*scale,height:10*scale))
        }
        ctx.draw(image,in:CGRect(x:pad+(contentWidth-image.width)/2,y:pad,width:image.width,height:image.height));ctx.restoreGState()
        ctx.addPath(path);ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.1).cgColor);ctx.setLineWidth(scale*0.5);ctx.strokePath()
        return ctx.makeImage()
    }
}
