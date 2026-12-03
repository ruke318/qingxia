import AppKit

@MainActor final class PinController:NSObject,NSWindowDelegate {
    private var panel:CapturePanel?
    var onClose:(()->Void)?
    init(image:CGImage,frame:CGRect) {
        super.init();let panel=CapturePanel(frame:frame);panel.level = .floating;panel.isMovableByWindowBackground=true;panel.hasShadow=true;panel.delegate=self
        let view=PinImageView(image:image,frame:CGRect(origin:.zero,size:frame.size));view.onClose={ [weak self] in self?.close() };panel.contentView=view;self.panel=panel
    }
    func show(){panel?.makeKeyAndOrderFront(nil)}
    func close(){panel?.delegate=nil;(panel?.contentView as? PinImageView)?.image=nil;panel?.contentView=nil;panel?.close();panel=nil;onClose?();onClose=nil}
    func windowWillClose(_ notification:Notification){close()}
}
@MainActor private final class PinImageView:NSView {
    var image:CGImage?
    var onClose:(()->Void)?
    override var acceptsFirstResponder:Bool{true}
    init(image:CGImage,frame:CGRect){self.image=image;super.init(frame:frame)}
    required init?(coder:NSCoder){fatalError("不支持归档")}
    override func draw(_ dirtyRect:NSRect){if let image {NSImage(cgImage:image,size:bounds.size).draw(in:bounds)}}
    override func mouseDown(with event:NSEvent){if event.clickCount==2 {onClose?()}else{window?.performDrag(with:event)}}
    override func keyDown(with event:NSEvent){if event.keyCode==53 {onClose?()}else if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="c",let image {CaptureExport.copy(image)}else{super.keyDown(with:event)}}
    override func scrollWheel(with event:NSEvent){guard let window else{return};let factor=event.scrollingDeltaY>0 ? 1.05:0.95;let frame=window.frame;let width=max(40,min(2000,frame.width*factor));let height=frame.height*width/frame.width;window.setFrame(CGRect(x:frame.midX-width/2,y:frame.midY-height/2,width:width,height:height),display:true)}
    override func rightMouseDown(with event:NSEvent){let menu=NSMenu();for (title,action) in [("复制",#selector(copyImage)),("保存",#selector(saveImage)),("关闭",#selector(closeImage))] {let item=NSMenuItem(title:title,action:action,keyEquivalent:"");item.target=self;menu.addItem(item)};NSMenu.popUpContextMenu(menu,with:event,for:self)}
    @objc private func copyImage(){if let image {CaptureExport.copy(image)}}
    @objc private func saveImage(){if let image {CaptureExport.save(image,window:window){_ in}}}
    @objc private func closeImage(){onClose?()}
}
