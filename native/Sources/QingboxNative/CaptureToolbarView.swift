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
    static let colorNames:[String]=["红色","黄色","绿色","蓝色","黑色","白色"]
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
    static func button(
        _ title:String,
        symbol:String?=nil,
        caption:String?=nil,
        tip:String?=nil,
        shortcut:String?=nil,
        accessibilityLabel:String?=nil,
        width:CGFloat=31,
        target:AnyObject?,
        action:Selector
    )->CaptureToolbarButton {
        let button=CaptureToolbarButton(title:title,target:target,action:action);button.symbol=symbol;button.caption=caption
        button.widthAnchor.constraint(equalToConstant:width).isActive=true;button.heightAnchor.constraint(equalToConstant:30).isActive=true
        button.configureTooltip(tip ?? title,shortcut:shortcut,accessibilityLabel:accessibilityLabel ?? title)
        return button
    }
}

@MainActor final class CaptureToolbarButton:NSButton {
    var symbol:String?
    var caption:String?
    var swatch:NSColor?
    var dotSize:CGFloat?
    var switchTrack=false
    var actionColor:NSColor?
    var tipTitle:String=""
    var shortcutHint:String?
    var onHoverChange:((CaptureToolbarButton,Bool)->Void)?
    private var hovered=false
    private var area:NSTrackingArea?
    func configureTooltip(_ tip:String,shortcut:String?=nil,accessibilityLabel:String?=nil) {
        tipTitle=tip;shortcutHint=shortcut
        let fullTip=shortcut.map{"\(tip)（\($0)）"} ?? tip
        toolTip=fullTip
        let label=accessibilityLabel ?? title
        setAccessibilityLabel(label)
        setAccessibilityHelp(fullTip == label ? nil:fullTip)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas();if let area {removeTrackingArea(area)}
        let area=NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(area);self.area=area
    }
    override func mouseEntered(with event:NSEvent){hovered=true;needsDisplay=true;onHoverChange?(self,true)}
    override func mouseExited(with event:NSEvent){hovered=false;needsDisplay=true;onHoverChange?(self,false)}
    override func draw(_ dirtyRect:NSRect) {
        let selected=state == .on
        let baseColor:NSColor=actionColor != nil ? .white:selected ? NSColor(calibratedRed:47/255,green:106/255,blue:80/255,alpha:1):CaptureVisual.ink
        let color=isEnabled ? baseColor:baseColor.withAlphaComponent(0.34)
        let fillAction=actionColor.map{isEnabled ? $0:$0.withAlphaComponent(0.45)}
        let background=fillAction ?? (selected && !switchTrack ? CaptureVisual.accent.withAlphaComponent(0.16):hovered && isEnabled ? CaptureVisual.ink.withAlphaComponent(0.08):.clear)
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
        let iconImage:NSImage?=symbol.flatMap {
            NSImage(systemSymbolName:$0,accessibilityDescription:accessibilityLabel() ?? title)?
                .withSymbolConfiguration(.init(pointSize:15,weight:.medium))?
                .withSymbolConfiguration(.init(paletteColors:[color]))
        }
        let iconBox:CGSize
        if let iconImage {
            let maxSide:CGFloat=17
            let natural=iconImage.size
            let scale=min(maxSide/max(natural.width,1),maxSide/max(natural.height,1),1)
            iconBox=CGSize(width:(natural.width*scale).rounded(.toNearestOrAwayFromZero),height:(natural.height*scale).rounded(.toNearestOrAwayFromZero))
        } else {
            iconBox = .zero
        }
        let textSize=(caption ?? "").size(withAttributes:[.font:NSFont.systemFont(ofSize:13)])
        let total=iconBox.width+(caption == nil ? 0:textSize.width+(iconImage == nil ? 0:5))
        let x=switchTrack ? 5:(bounds.width-total)/2
        if let iconImage {
            iconImage.draw(in:CGRect(x:x,y:bounds.midY-iconBox.height/2,width:iconBox.width,height:iconBox.height))
        }
        if let caption {
            caption.draw(at:CGPoint(x:x+(iconImage == nil ? 0:iconBox.width+5),y:bounds.midY-textSize.height/2),withAttributes:[.font:NSFont.systemFont(ofSize:13),.foregroundColor:color])
        }
    }
}

/// 截图覆盖窗内即时悬停提示：同窗渲染于 screenSaver 层级之上，不依赖系统延迟 toolTip。
@MainActor final class CaptureTooltipView:NSView {
    private(set) var titleText:String=""
    private(set) var shortcutText:String?
    private let titleFont=NSFont.systemFont(ofSize:12,weight:.medium)
    private let shortcutFont=NSFont.systemFont(ofSize:11,weight:.medium)
    var displayText:String {
        if let shortcutText,!shortcutText.isEmpty {return "\(titleText)（\(shortcutText)）"}
        return titleText
    }
    override init(frame:CGRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.backgroundColor=NSColor(calibratedRed:28/255,green:32/255,blue:38/255,alpha:0.92).cgColor
        layer?.cornerRadius=6
        layer?.borderWidth=0.5
        layer?.borderColor=NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.shadowColor=NSColor.black.cgColor
        layer?.shadowOpacity=0.28
        layer?.shadowRadius=8
        layer?.shadowOffset=CGSize(width:0,height:-2)
        isHidden=true
    }
    required init?(coder:NSCoder){fatalError("不支持从归档创建提示气泡")}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    func update(title:String,shortcut:String?) {
        titleText=title;shortcutText=shortcut
        needsDisplay=true
    }
    func preferredSize()->CGSize {
        let titleSize=titleText.size(withAttributes:[.font:titleFont])
        var width=ceil(titleSize.width)+16
        if let shortcutText,!shortcutText.isEmpty {
            let keySize=shortcutText.size(withAttributes:[.font:shortcutFont])
            width += 6+ceil(keySize.width)+10
        }
        return CGSize(width:max(36,width),height:26)
    }
    override func draw(_ dirtyRect:NSRect) {
        let titleAttrs:[NSAttributedString.Key:Any]=[.font:titleFont,.foregroundColor:NSColor.white]
        let titleSize=titleText.size(withAttributes:titleAttrs)
        var x:CGFloat=8
        titleText.draw(at:CGPoint(x:x,y:(bounds.height-titleSize.height)/2),withAttributes:titleAttrs)
        x += ceil(titleSize.width)
        if let shortcutText,!shortcutText.isEmpty {
            x += 6
            let keyAttrs:[NSAttributedString.Key:Any]=[.font:shortcutFont,.foregroundColor:NSColor.white.withAlphaComponent(0.86)]
            let keySize=shortcutText.size(withAttributes:keyAttrs)
            let pillWidth=ceil(keySize.width)+10
            let pillRect=CGRect(x:x,y:(bounds.height-18)/2,width:pillWidth,height:18)
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect:pillRect,xRadius:4,yRadius:4).fill()
            shortcutText.draw(at:CGPoint(x:pillRect.minX+5,y:(bounds.height-keySize.height)/2),withAttributes:keyAttrs)
        }
    }
}
