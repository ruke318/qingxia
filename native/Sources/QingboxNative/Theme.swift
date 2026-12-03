import AppKit

@MainActor enum Theme {
    static let accent = NSColor(calibratedRed: 63/255, green: 127/255, blue: 99/255, alpha: 1)
    static let surface = NSColor(calibratedRed: 0.98, green: 0.98, blue: 0.96, alpha: 0.96)
    static let ink = NSColor(calibratedRed:0.125,green:0.149,blue:0.176,alpha:1)
    static let secondary = NSColor(calibratedRed:0.165,green:0.192,blue:0.231,alpha:0.56)
    static func surface(frame:NSRect) -> (container:NSView,content:NSView) {
        let content=NSView(frame:NSRect(origin:.zero,size:frame.size))
        content.autoresizingMask=[.width,.height]
        let container=NSView(frame:frame)
        container.wantsLayer=true;container.layer?.cornerRadius=18;container.layer?.masksToBounds=true
        if #available(macOS 26.0, *) {
            // 与旧版 native_window.rs 相同：高光外扩到裁切区域之外，保留玻璃本身。
            let glass=NSGlassEffectView(frame:content.bounds.insetBy(dx:-4,dy:-4))
            glass.style = .regular;glass.cornerRadius=22;glass.tintColor=NSColor(white:1,alpha:0.3)
            glass.autoresizingMask=[.width,.height];container.addSubview(glass)
        }else{
            let material=NSVisualEffectView(frame:content.bounds)
            material.material = .popover;material.state = .active;material.blendingMode = .behindWindow
            material.autoresizingMask=[.width,.height];container.addSubview(material)
            let tint=NSView(frame:content.bounds);tint.autoresizingMask=[.width,.height]
            tint.wantsLayer=true;tint.layer?.backgroundColor=NSColor(white:1,alpha:0.36).cgColor
            container.addSubview(tint)
        }
        container.addSubview(content)
        container.layer?.borderWidth=0.5;container.layer?.borderColor=NSColor(calibratedRed:42/255,green:49/255,blue:59/255,alpha:0.14).cgColor
        return(container,content)
    }
    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = ink; return label
    }
    static func button(_ title: String, target: AnyObject?, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action); button.bezelStyle = .rounded; return button
    }
    static func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY; stack.spacing = spacing
        if !vertical{stack.distribution = .fill}
        return stack
    }
}
extension NSView {
    func pin(to parent: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset), trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset), topAnchor.constraint(equalTo: parent.topAnchor, constant: inset), bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)])
    }
}
