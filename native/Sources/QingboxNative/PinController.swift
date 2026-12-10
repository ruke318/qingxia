import AppKit

@MainActor final class PinController:NSObject,NSWindowDelegate {
    static let minimumSide:CGFloat=40
    static let maximumScale:CGFloat=4
    static let scrollThrottle:TimeInterval=0.03
    private(set) var panel:CapturePanel?
    var onClose:(()->Void)?
    init(image:CGImage,frame:CGRect) {
        super.init();let panel=CapturePanel(frame:frame);panel.level = .floating;panel.isMovableByWindowBackground=true;panel.hasShadow=true;panel.delegate=self
        let view=PinImageView(image:image,frame:CGRect(origin:.zero,size:panel.frame.size),originalSize:frame.size);view.onClose={ [weak self] in self?.close() };panel.contentView=view;self.panel=panel
    }
    func show(){panel?.makeKeyAndOrderFront(nil)}
    func close(){panel?.delegate=nil;(panel?.contentView as? PinImageView)?.image=nil;panel?.contentView=nil;panel?.close();panel=nil;onClose?();onClose=nil}
    func windowWillClose(_ notification:Notification){close()}
    static func scaledFrame(from frame:CGRect,originalSize:CGSize,factor:CGFloat)->CGRect {
        guard originalSize.width>0,originalSize.height>0,frame.width>0,frame.height>0,factor.isFinite,factor>0 else{return frame}
        let shortestOriginal=min(originalSize.width,originalSize.height)
        let minScale=min(minimumSide,shortestOriginal)/shortestOriginal
        let currentScale=frame.width/originalSize.width
        let nextScale=max(minScale,min(maximumScale,currentScale*factor))
        let width=originalSize.width*nextScale,height=originalSize.height*nextScale
        return CGRect(x:frame.midX-width/2,y:frame.midY-height/2,width:width,height:height)
    }
}
@MainActor final class PinImageView:NSView {
    var image:CGImage?
    let originalSize:CGSize
    var onClose:(()->Void)?
    private var lastScrollTime:TimeInterval = -1
    override var acceptsFirstResponder:Bool{true}
    init(image:CGImage,frame:CGRect,originalSize:CGSize?=nil){self.image=image;self.originalSize=originalSize ?? frame.size;super.init(frame:frame)}
    required init?(coder:NSCoder){fatalError("不支持归档")}
    override func draw(_ dirtyRect:NSRect){if let image {NSImage(cgImage:image,size:bounds.size).draw(in:bounds)}}
    override func mouseDown(with event:NSEvent){if event.clickCount==2 {onClose?()}else{window?.performDrag(with:event)}}
    override func keyDown(with event:NSEvent){
        if event.keyCode==53 {onClose?()}
        else if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="c",let image {CaptureExport.copy(image)}
        else if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="0" {resetScale()}
        else{super.keyDown(with:event)}
    }
    override func scrollWheel(with event:NSEvent){
        handleScroll(deltaX:event.scrollingDeltaX,deltaY:event.scrollingDeltaY,phase:event.phase,momentumPhase:event.momentumPhase,hasPreciseDeltas:event.hasPreciseScrollingDeltas,timestamp:event.timestamp)
    }
    func handleScroll(deltaX:CGFloat=0,deltaY:CGFloat,phase:NSEvent.Phase=[],momentumPhase:NSEvent.Phase=[],hasPreciseDeltas:Bool=false,timestamp:TimeInterval=0){
        guard let window,deltaY != 0,momentumPhase.isEmpty else{return}
        if phase == .ended || phase == .cancelled || phase == .mayBegin {return}
        if hasPreciseDeltas && abs(deltaX)>abs(deltaY) {return}
        if lastScrollTime >= 0 && timestamp >= lastScrollTime && timestamp - lastScrollTime < PinController.scrollThrottle {return}
        lastScrollTime=timestamp
        let step:CGFloat=hasPreciseDeltas ? min(0.08,max(0.01,abs(deltaY)*0.006)) : 0.05
        let factor:CGFloat=deltaY>0 ? (1+step) : (1/(1+step))
        let next=PinController.scaledFrame(from:window.frame,originalSize:originalSize,factor:factor)
        if next != window.frame {window.setFrame(next,display:true)}
    }
    override func rightMouseDown(with event:NSEvent){
        let menu=NSMenu()
        for (title,action) in [("复制",#selector(copyImage)),("保存",#selector(saveImage)),("还原 100%",#selector(resetScale)),("关闭",#selector(closeImage))] {
            let item=NSMenuItem(title:title,action:action,keyEquivalent:"");item.target=self;menu.addItem(item)
        }
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    @objc private func copyImage(){if let image {CaptureExport.copy(image)}}
    @objc private func saveImage(){if let image {CaptureExport.save(image,window:window){_ in}}}
    @objc func resetScale(){
        guard let window else{return}
        let frame=window.frame
        window.setFrame(CGRect(x:frame.midX-originalSize.width/2,y:frame.midY-originalSize.height/2,width:originalSize.width,height:originalSize.height),display:true)
    }
    @objc private func closeImage(){onClose?()}
}
