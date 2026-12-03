import AppKit
import CoreImage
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
    private var tracking:NSTrackingArea?
    override var acceptsFirstResponder:Bool {true}
    init(image:CGImage,frame:CGRect,recording:Bool) {self.image=image;self.recording=recording;super.init(frame:frame);wantsLayer=true}
    required init?(coder:NSCoder){fatalError("不支持从归档创建截图视图")}
    override func updateTrackingAreas() {super.updateTrackingAreas();if let tracking {removeTrackingArea(tracking)};tracking=NSTrackingArea(rect:bounds,options:[.activeAlways,.mouseMoved,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(tracking!)}
    func releaseResources() {editor?.delegate=nil;editor?.removeFromSuperview();editor=nil;blurContext?.clearCaches();blurContext=nil;annotationDraft=nil;image=nil;history.clear();draft=nil;controls?.removeFromSuperview();controls=nil;styleControls?.removeFromSuperview();styleControls=nil;onAction=nil;onPreference=nil;if let tracking {removeTrackingArea(tracking)};tracking=nil;needsDisplay=true}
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
        controls?.isHidden=true;styleControls?.isHidden=true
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
        if [51,117].contains(event.keyCode),let selectedAnnotation {history.remove(at:selectedAnnotation);self.selectedAnnotation=nil;needsDisplay=true;return}
        if event.keyCode==53 {onAction?("取消",self);return}
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers {case "z": selectedAnnotation=nil;if event.modifierFlags.contains(.shift){history.redo()}else{history.undo()};needsDisplay=true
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
        controls?.removeFromSuperview();styleControls?.removeFromSuperview();styleControls=nil
        guard !selection.isEmpty else{return}
        var views:[NSView]=[]
        func button(_ title:String,_ symbol:String,caption:String?=nil,width:CGFloat=31)->CaptureToolbarButton {
            CaptureVisual.button(title,symbol:symbol,caption:caption,width:width,target:self,action:#selector(action(_:)))
        }
        if recording {
            for (title,symbol,value,width) in [("系统声音","speaker.wave.2",systemAudio,96.0),("麦克风","mic",microphone,83.0),("点击圆圈","target",clicks,96.0)] {
                let b=button(title,symbol,caption:title,width:width);b.setButtonType(.pushOnPushOff);b.state=value ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator());views.append(button("取消","xmark"))
            let begin=button("开始录制","record.circle.fill",caption:"开始录制",width:104);begin.actionColor=CaptureVisual.recordAction;views.append(begin)
        } else {
            let tools:[(CaptureTool,String)]=[(.rectangle,"rectangle"),(.line,"line.diagonal"),(.arrow,"arrow.up.right"),(.pen,"scribble"),(.text,"textformat"),(.step,"1.circle"),(.blur,"rectangle.dashed"),(.cover,"rectangle.fill")]
            for (index,pair) in tools.enumerated() {
                let title = pair.0.rawValue
                let b=CaptureVisual.button(title,symbol:pair.1,caption:title,width:62,target:self,action:#selector(chooseTool(_:)));b.tag=index
                b.state=tool==pair.0 || (pair.0 == .line && tool == .wave) ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator());views += [button("撤销","arrow.uturn.backward",caption:"撤销",width:62),button("重做","arrow.uturn.forward",caption:"重做",width:62)]
            views.append(CaptureVisual.separator())
            let frame=CaptureVisual.button("外壳",caption:"外壳",width:68,target:self,action:#selector(action(_:)));frame.switchTrack=true;frame.setButtonType(.pushOnPushOff);frame.state=shell ? .on:.off;views.append(frame)
            let long=button("长截图","arrow.down.to.line.compact",caption:"长截图",width:77)
            long.isEnabled=history.items.isEmpty
            if !long.isEnabled { long.toolTip = "撤销标注后可使用长截图" }
            views += [long,button("贴图","pin",caption:"贴图",width:62),button("取消","xmark",caption:"取消",width:62),button("保存","arrow.down.to.line",caption:"保存",width:62)]
            let done=button("复制","doc.on.doc",caption:"复制",width:62);done.actionColor=CaptureVisual.accent;views.append(done)
        }
        let stack=CaptureVisual.bar(views),size=stack.fittingSize
        let y=selection.minY>=54 ? selection.minY-46:bounds.height-selection.maxY>=54 ? selection.maxY+8:selection.minY+8
        stack.frame=CGRect(x:max(8,min(bounds.width-size.width-8,selection.maxX-size.width)),y:y,width:size.width,height:38)
        addSubview(stack);controls=stack
        if !recording && (tool != .select || selectedAnnotation != nil) {showStyleControls(below:stack)}
    }
    private func showStyleControls(below toolbar:NSView) {
        let styleTool=selectedAnnotation.flatMap {history.items.indices.contains($0) ? history.items[$0].tool:nil} ?? tool
        var views:[NSView]=[]
        if styleTool != .blur {
            for (index,color) in CaptureVisual.colors.enumerated() {
                let b=CaptureVisual.button("标注颜色",width:24,target:self,action:#selector(chooseColor(_:)));b.swatch=color;b.tag=index;b.state=self.color==color ? .on:.off;views.append(b)
            }
            views.append(CaptureVisual.separator())
        }
        for (index,size) in [2.0,4.0,6.0].enumerated() {
            let b=CaptureVisual.button(["细","中","粗"][index],width:26,target:self,action:#selector(chooseWidth(_:)));b.dotSize=CGFloat(4+index*4);b.tag=index;b.state=width==size ? .on:.off;views.append(b)
        }
        if [.line,.wave].contains(styleTool) {
            views.append(CaptureVisual.separator())
            for (index,symbol) in ["line.diagonal","waveform.path"].enumerated() {let b=CaptureVisual.button(index==0 ? "直线":"波浪线",symbol:symbol,width:28,target:self,action:#selector(chooseLine(_:)));b.tag=index;b.state=(tool == .wave)==(index==1) ? .on:.off;views.append(b)}
        }
        let style=CaptureVisual.bar(views,height:34,radius:8),size=style.fittingSize
        style.frame=CGRect(x:toolbar.frame.minX,y:toolbar.frame.minY>=48 ? toolbar.frame.minY-40:toolbar.frame.maxY+6,width:size.width,height:34)
        addSubview(style);styleControls=style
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
            let circle=CGRect(x:first.x-13,y:first.y-13,width:26,height:26);NSBezierPath(ovalIn:circle).fill()
            a.text.draw(at:CGPoint(x:first.x-5,y:first.y-8),withAttributes:[.font:NSFont.boldSystemFont(ofSize:14),.foregroundColor:NSColor.white])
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
    func export()->CGImage? {
        commitText();guard let image,!selection.isEmpty else{return nil}
        let scale=CGFloat(image.width)/bounds.width, crop=CaptureGeometry.pixelRect(selection,screen:bounds,pixels:CGSize(width:image.width,height:image.height))
        guard let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        context.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));context.scaleBy(x:scale,y:scale)
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:context,flipped:false)
        for (index,var item) in history.items.enumerated() {if item.tool == .step {item.text=String(history.stepNumber(at:index))};paint(item)};NSGraphicsContext.restoreGraphicsState()
        guard let result=context.makeImage()?.cropping(to:crop) else{return nil}
        return shell ? CaptureExport.withShell(result,scale:scale):result
    }
}
private extension NSBezierPath {func withWidth(_ value:CGFloat)->NSBezierPath {lineWidth=value;return self}}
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
