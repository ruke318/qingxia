import AppKit

/// 对照旧版 capture.css/record.css 的固定浅色视觉参数，不依赖系统按钮外观。
@MainActor enum CaptureVisual {
    static let ink=NSColor(calibratedRed:38/255,green:43/255,blue:49/255,alpha:1)
    static let accent=NSColor(calibratedRed:63/255,green:127/255,blue:99/255,alpha:1)
    static let selection=NSColor(calibratedRed:101/255,green:199/255,blue:1,alpha:1)
    static let record=NSColor(calibratedRed:232/255,green:86/255,blue:91/255,alpha:1)
    static let recordAction=NSColor(calibratedRed:216/255,green:68/255,blue:73/255,alpha:1)
    static let colors:[NSColor]=[
        NSColor(calibratedRed:229/255,green:72/255,blue:77/255,alpha:1),
        NSColor(calibratedRed:245/255,green:165/255,blue:36/255,alpha:1),
        NSColor(calibratedRed:48/255,green:164/255,blue:108/255,alpha:1),
        NSColor(calibratedRed:59/255,green:130/255,blue:246/255,alpha:1),
        NSColor(calibratedRed:31/255,green:35/255,blue:40/255,alpha:1),.white]
    static func bar(_ views:[NSView],height:CGFloat=38,radius:CGFloat=9)->NSStackView {
        let bar=NSStackView(views:views);bar.orientation = .horizontal;bar.alignment = .centerY;bar.spacing=2
        bar.edgeInsets=NSEdgeInsets(top:(height-30)/2,left:4,bottom:(height-30)/2,right:4);bar.appearance=NSAppearance(named:.aqua)
        bar.wantsLayer=true;bar.layer?.backgroundColor=NSColor(calibratedRed:250/255,green:251/255,blue:250/255,alpha:0.96).cgColor
        bar.layer?.cornerRadius=radius;bar.layer?.borderColor=NSColor.black.withAlphaComponent(0.12).cgColor;bar.layer?.borderWidth=0.5
        bar.layer?.shadowColor=NSColor.black.cgColor;bar.layer?.shadowOpacity=0.28;bar.layer?.shadowRadius=12;bar.layer?.shadowOffset=CGSize(width:0,height:-6)
        bar.heightAnchor.constraint(equalToConstant:height).isActive=true
        return bar
    }
    static func separator()->NSView {
        let holder=NSView(frame:CGRect(x:0,y:0,width:7,height:18)),line=NSView(frame:CGRect(x:3,y:0,width:1,height:18))
        line.wantsLayer=true;line.layer?.backgroundColor=ink.withAlphaComponent(0.15).cgColor;holder.addSubview(line)
        holder.widthAnchor.constraint(equalToConstant:7).isActive=true;holder.heightAnchor.constraint(equalToConstant:18).isActive=true
        return holder
    }
    static func button(_ title:String,symbol:String?=nil,caption:String?=nil,width:CGFloat=31,target:AnyObject?,action:Selector)->CaptureToolbarButton {
        let button=CaptureToolbarButton(title:title,target:target,action:action);button.symbol=symbol;button.caption=caption
        button.widthAnchor.constraint(equalToConstant:width).isActive=true;button.heightAnchor.constraint(equalToConstant:30).isActive=true
        button.toolTip=title;button.setAccessibilityLabel(title);return button
    }
}

@MainActor final class CaptureToolbarButton:NSButton {
    var symbol:String?
    var caption:String?
    var swatch:NSColor?
    var dotSize:CGFloat?
    var switchTrack=false
    var actionColor:NSColor?
    private var hovered=false
    private var area:NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas();if let area {removeTrackingArea(area)}
        let area=NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(area);self.area=area
    }
    override func mouseEntered(with event:NSEvent){hovered=true;needsDisplay=true}
    override func mouseExited(with event:NSEvent){hovered=false;needsDisplay=true}
    override func draw(_ dirtyRect:NSRect) {
        let selected=state == .on,color: NSColor=actionColor != nil ? .white:selected ? NSColor(calibratedRed:47/255,green:106/255,blue:80/255,alpha:1):CaptureVisual.ink
        let background=actionColor ?? (selected && !switchTrack ? CaptureVisual.accent.withAlphaComponent(0.16):hovered ? CaptureVisual.ink.withAlphaComponent(0.08):.clear)
        background.setFill();NSBezierPath(roundedRect:bounds,xRadius:6,yRadius:6).fill()
        if let swatch {
            let circle=CGRect(x:bounds.midX-10,y:bounds.midY-10,width:20,height:20)
            swatch.setFill();NSBezierPath(ovalIn:circle).fill();NSColor.black.withAlphaComponent(0.18).setStroke();NSBezierPath(ovalIn:circle).stroke()
            if selected {CaptureVisual.accent.setStroke();let ring=NSBezierPath(ovalIn:circle.insetBy(dx:-3,dy:-3));ring.lineWidth=1.5;ring.stroke()};return
        }
        if let dotSize {color.setFill();NSBezierPath(ovalIn:CGRect(x:bounds.midX-dotSize/2,y:bounds.midY-dotSize/2,width:dotSize,height:dotSize)).fill();return}
        if switchTrack {
            (selected ? CaptureVisual.accent:NSColor(calibratedWhite:0.72,alpha:1)).setFill()
            let track=CGRect(x:bounds.maxX-31,y:bounds.midY-8,width:26,height:16);NSBezierPath(roundedRect:track,xRadius:8,yRadius:8).fill()
            NSColor.white.setFill();NSBezierPath(ovalIn:CGRect(x:track.minX+(selected ? 12:2),y:track.minY+2,width:12,height:12)).fill()
        }
        let textSize=(caption ?? "").size(withAttributes:[.font:NSFont.systemFont(ofSize:13)])
        let total=(symbol == nil ? 0:17)+(caption == nil ? 0:textSize.width+(symbol == nil ? 0:5))
        let x=switchTrack ? 5:(bounds.width-total)/2
        if let symbol,let image=NSImage(systemSymbolName:symbol,accessibilityDescription:title)?.withSymbolConfiguration(.init(pointSize:17,weight:.regular))?.withSymbolConfiguration(.init(paletteColors:[color])) {
            image.draw(in:CGRect(x:x,y:bounds.midY-8.5,width:17,height:17))
        }
        if let caption {caption.draw(at:CGPoint(x:x+(symbol == nil ? 0:22),y:bounds.midY-textSize.height/2),withAttributes:[.font:NSFont.systemFont(ofSize:13),.foregroundColor:color])}
    }
}
