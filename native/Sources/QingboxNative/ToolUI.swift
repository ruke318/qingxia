import AppKit

// 公共原生工具容器与基础控件，复用 Theme / DesignSystem 浅色毛玻璃与系统强调色体系。
@MainActor enum ToolUI {
    static var border: NSColor { Theme.border }
    static var wash: NSColor { Theme.surfaceL1 }
    static var selected: NSColor { Theme.accentPalette.selected }

    static func panel(_ color: NSColor = .clear) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = color.cgColor
        return v
    }

    static func line() -> NSView {
        let v = panel(border)
        v.heightAnchor.constraint(equalToConstant: 1).isActive = true
        v.setContentHuggingPriority(.required, for: .vertical)
        v.setContentCompressionResistancePriority(.required, for: .vertical)
        return v
    }

    static func label(_ title: String, size: CGFloat = 11, secondary: Bool = true) -> NSTextField {
        let v = Theme.label(title, size: max(11, size))
        v.textColor = secondary ? Theme.secondary : Theme.ink
        return v
    }

    static func button(_ title: String, target: AnyObject?, action: Selector, primary: Bool = false) -> ToolButton {
        let b = ToolButton(frame: .zero)
        b.title = title
        b.target = target
        b.action = action
        b.primary = primary
        return b
    }

    static func fill(_ child: NSView, in parent: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        parent.addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom)
        ])
    }

    static func bar(_ items: [NSView], height: CGFloat, padding: CGFloat = 16, wash: Bool = false) -> NSView {
        let v = panel(wash ? self.wash : .clear)
        let row = Theme.stack(items, vertical: false, spacing: 8)
        fill(row, in: v, insets: NSEdgeInsets(top: 0, left: padding, bottom: 0, right: padding))
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        v.setContentHuggingPriority(.required, for: .vertical)
        v.setContentCompressionResistancePriority(.required, for: .vertical)
        return v
    }

    static func spacer() -> NSView {
        let v = NSView()
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return v
    }

    static func stack(_ items: [NSView]) -> NSStackView {
        let v = Theme.stack(items, spacing: 0)
        v.alignment = .leading
        for child in items { child.widthAnchor.constraint(equalTo: v.widthAnchor).isActive = true }
        return v
    }

    @MainActor final class EditorStyle: NSObject {
        let size: CGFloat
        let font: NSFont
        let paragraphStyle: NSParagraphStyle

        init(size: CGFloat) {
            self.size = size
            self.font = .monospacedSystemFont(ofSize: size, weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = size * 0.55
            self.paragraphStyle = (paragraph.copy() as? NSParagraphStyle) ?? paragraph
            super.init()
        }

        var baseAttributes: [NSAttributedString.Key: Any] {
            [.font: font, .paragraphStyle: paragraphStyle, .foregroundColor: Theme.ink]
        }
    }

    private static var editorStyleKey: UInt8 = 0

    static func editorStyle(for text: NSTextView) -> EditorStyle {
        if let existing = objc_getAssociatedObject(text, &editorStyleKey) as? EditorStyle {
            return existing
        }
        let fallback = EditorStyle(size: text.font?.pointSize ?? 14)
        objc_setAssociatedObject(text, &editorStyleKey, fallback, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return fallback
    }

    static func editorAttributes(for text: NSTextView) -> [NSAttributedString.Key: Any] {
        editorStyle(for: text).baseAttributes
    }

    static func syncEditorTypingAttributes(_ text: NSTextView) {
        let style = editorStyle(for: text)
        if text.defaultParagraphStyle != style.paragraphStyle {
            text.defaultParagraphStyle = style.paragraphStyle
        }
        if text.hasMarkedText() {
            var attrs = text.typingAttributes
            attrs[.font] = style.font
            attrs[.paragraphStyle] = style.paragraphStyle
            if attrs[.foregroundColor] == nil {
                attrs[.foregroundColor] = Theme.ink
            }
            text.typingAttributes = attrs
        } else {
            text.typingAttributes = style.baseAttributes
        }
    }

    static func applyEditorStyle(to text: NSTextView, resetForegroundColor: Bool = true) {
        let style = editorStyle(for: text)
        if let storage = text.textStorage, storage.length > 0 {
            let range = NSRange(location: 0, length: storage.length)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: style.font,
                .paragraphStyle: style.paragraphStyle
            ]
            if resetForegroundColor {
                attrs[.foregroundColor] = Theme.ink
            }
            storage.beginEditing()
            storage.addAttributes(attrs, range: range)
            storage.endEditing()
        }
        syncEditorTypingAttributes(text)
        (text.enclosingScrollView?.verticalRulerView as? EditorGutterView)?.needsDisplay = true
    }

    static func editor(_ text: NSTextView, size: CGFloat = 14, inset: CGFloat = 19, gutter: Bool = false) -> NSScrollView {
        let scroll = ToolEditorScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.scrollerStyle = .overlay
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        scroll.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        scroll.documentView = text
        let style = EditorStyle(size: size)
        objc_setAssociatedObject(text, &editorStyleKey, style, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        text.isRichText = false
        text.importsGraphics = false
        text.usesFontPanel = false
        text.allowsUndo = true
        text.drawsBackground = false
        text.textColor = Theme.ink
        text.insertionPointColor = Theme.accent
        text.font = style.font
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 20, height: inset)
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.defaultParagraphStyle = style.paragraphStyle
        text.typingAttributes = style.baseAttributes
        text.selectedTextAttributes = [.backgroundColor: Theme.accentPalette.selection]
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        if gutter {
            scroll.verticalRulerView = EditorGutterView(textView: text, scrollView: scroll)
            scroll.hasVerticalRuler = true
            scroll.rulersVisible = true
        }
        scroll.syncDocumentMinimumHeight()
        return scroll
    }

    static func syntax(_ text: NSTextView, kind: String) {
        let style = editorStyle(for: text)
        guard let storage = text.textStorage else {
            syncEditorTypingAttributes(text)
            return
        }
        let range = NSRange(location: 0, length: storage.length)
        if range.length > 0 {
            storage.beginEditing()
            storage.addAttributes(style.baseAttributes, range: range)
            let accentText = Theme.accentPalette.accentText
            let rules: [(String, NSColor)] = kind == "JSON"
                ? [("\\b(?:true|false|null|[0-9]+(?:\\.[0-9]+)?)\\b", NSColor(srgbRed: 0.09, green: 0.36, blue: 0.69, alpha: 1))]
                : kind == "Hosts"
                    ? [("(?m)#.*$", Theme.secondary), ("(?m)^\\s*[0-9a-fA-F:.]+", NSColor(srgbRed: 0.09, green: 0.36, blue: 0.69, alpha: 1))]
                    : [("</?[^>]+>", NSColor(srgbRed: 0.48, green: 0.29, blue: 0.53, alpha: 1)), ("\"[^\"]*\"", accentText)]
            for (pattern, color) in rules {
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    for match in regex.matches(in: text.string, range: range) {
                        storage.addAttribute(.foregroundColor, value: color, range: match.range)
                    }
                }
            }
            if kind == "JSON", let strings = try? NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#) {
                let source = text.string as NSString
                for match in strings.matches(in: text.string, range: range) {
                    let tail = source.substring(from: NSMaxRange(match.range)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let color = tail.hasPrefix(":") ? NSColor(srgbRed: 0.48, green: 0.29, blue: 0.53, alpha: 1) : accentText
                    storage.addAttribute(.foregroundColor, value: color, range: match.range)
                }
            }
            storage.endEditing()
        }
        syncEditorTypingAttributes(text)
        (text.enclosingScrollView?.verticalRulerView as? EditorGutterView)?.needsDisplay = true
    }
}

@MainActor class ToolEditorTextView: NSTextView {
    override func paste(_ sender: Any?) {
        ToolUI.syncEditorTypingAttributes(self)
        super.pasteAsPlainText(sender)
        ToolUI.syncEditorTypingAttributes(self)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        ToolUI.syncEditorTypingAttributes(self)
        super.pasteAsPlainText(sender)
        ToolUI.syncEditorTypingAttributes(self)
    }

    override func didChangeText() {
        ToolUI.applyEditorStyle(to: self, resetForegroundColor: false)
        super.didChangeText()
        ToolUI.syncEditorTypingAttributes(self)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        ToolUI.syncEditorTypingAttributes(self)
    }
}

@MainActor final class ToolEditorScrollView: NSScrollView {
    override func layout() {
        super.layout()
        syncDocumentMinimumHeight()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncDocumentMinimumHeight()
    }

    override func mouseDown(with event: NSEvent) {
        if let textView = documentView as? NSTextView, textView.isEditable {
            window?.makeFirstResponder(textView)
            let location = textView.convert(event.locationInWindow, from: nil)
            if textView.bounds.contains(location) {
                textView.mouseDown(with: event)
                return
            }
            let end = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: end, length: 0))
            return
        }
        super.mouseDown(with: event)
    }

    func syncDocumentMinimumHeight() {
        guard let textView = documentView as? NSTextView else { return }
        let visible = contentSize
        guard visible.width > 0 || visible.height > 0 else { return }
        let minHeight = max(0, visible.height)
        if abs(textView.minSize.height - minHeight) > 0.5 {
            textView.minSize = NSSize(width: 0, height: minHeight)
        }
        let targetWidth = visible.width > 0 ? visible.width : textView.frame.width
        var contentHeight: CGFloat = 0
        if let layout = textView.layoutManager, let container = textView.textContainer {
            if targetWidth > 0 && abs(container.containerSize.width - max(0, targetWidth - textView.textContainerInset.width * 2)) > 0.5 {
                container.containerSize = NSSize(width: max(0, targetWidth - textView.textContainerInset.width * 2), height: CGFloat.greatestFiniteMagnitude)
            }
            layout.ensureLayout(for: container)
            contentHeight = ceil(layout.usedRect(for: container).height + textView.textContainerInset.height * 2)
        }
        let targetHeight = max(contentHeight, minHeight)
        if abs(textView.frame.width - targetWidth) > 0.5 || abs(textView.frame.height - targetHeight) > 0.5 {
            textView.setFrameSize(NSSize(width: targetWidth, height: targetHeight))
        }
    }
}

@MainActor final class ToolButton: NSButton {
    var quiet = false { didSet { needsDisplay = true } }
    var primary = false { didSet { needsDisplay = true } }
    var selected = false { didSet { needsDisplay = true } }
    var destructive = false { didSet { needsDisplay = true } }

    private(set) var isHovered = false
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    var isDestructiveStyle: Bool {
        destructive || contentTintColor == .systemRed
    }

    override var contentTintColor: NSColor? {
        didSet { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        font = Theme.Font.control
        focusRingType = .none
        accentObserver = NotificationCenter.default.addObserver(
            forName: Theme.accentDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.needsDisplay = true }
        }
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    deinit {
        if let accentObserver { NotificationCenter.default.removeObserver(accentObserver) }
    }

    override var wantsUpdateLayer: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        let currentFont = font ?? Theme.Font.control
        return NSSize(width: max(30, ceil((title as NSString).size(withAttributes: [.font: currentFont]).width) + 22), height: 30)
    }

    func resolvedForegroundColor() -> NSColor {
        let palette = Theme.accentPalette
        let base: NSColor
        if isDestructiveStyle {
            base = Theme.danger
        } else if primary {
            base = palette.onAccent
        } else if selected {
            base = palette.accentText
        } else if quiet {
            base = isHovered ? Theme.ink : Theme.secondary
        } else {
            base = Theme.ink
        }
        return base.withAlphaComponent(base.alphaComponent * (isEnabled ? 1 : 0.42))
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Theme.accentPalette
        let alpha: CGFloat = isEnabled ? 1 : 0.42
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.button, yRadius: Theme.Radius.button)

        var fillColor: NSColor?
        var strokeColor: NSColor?
        var drawShadow = false

        if isDestructiveStyle {
            fillColor = isHighlighted || isHovered ? Theme.dangerSoftHover : Theme.dangerSoft
            strokeColor = Theme.dangerBorder
        } else if primary {
            if isHighlighted {
                fillColor = palette.accentHover.blended(withFraction: 0.14, of: .black) ?? palette.accentHover
            } else if isHovered {
                fillColor = palette.accentHover
            } else {
                fillColor = palette.accent
            }
            drawShadow = isEnabled
        } else if selected {
            fillColor = isHighlighted ? palette.accentSoftHover : (isHovered ? palette.accentSoftHover : palette.selected)
            strokeColor = palette.accentBorder
        } else if quiet {
            if isHighlighted {
                fillColor = Theme.pressed
            } else if isHovered {
                fillColor = Theme.hover
            }
        } else {
            fillColor = isHighlighted ? Theme.pressed : (isHovered ? Theme.surfaceL2Hover : Theme.surfaceL2)
            strokeColor = Theme.borderControl
            drawShadow = isEnabled && !isHighlighted
        }

        if drawShadow, let fillColor {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = Theme.controlShadow
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2
            shadow.set()
            fillColor.withAlphaComponent(fillColor.alphaComponent * alpha).setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else if let fillColor {
            fillColor.withAlphaComponent(fillColor.alphaComponent * alpha).setFill()
            shape.fill()
        }

        if let strokeColor {
            strokeColor.withAlphaComponent(strokeColor.alphaComponent * alpha).setStroke()
            shape.lineWidth = 0.75
            shape.stroke()
        }

        let currentFont = font ?? Theme.Font.control
        let attributes: [NSAttributedString.Key: Any] = [
            .font: currentFont,
            .foregroundColor: resolvedForegroundColor()
        ]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
}

@MainActor final class ToolRowView: QBHoverRowView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        showsAccentIndicator = false
        rowHorizontalInset = 3
        rowVerticalInset = 2
    }
    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
}

@MainActor final class EditorGutterView: NSRulerView {
    private weak var textView: NSTextView?
    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 52
        textView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSView.frameDidChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        scrollView.contentView.postsBoundsChangedNotifications = true
    }
    required init(coder: NSCoder) { fatalError("不支持归档初始化") }
    @objc private func refresh() { needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) { drawHashMarksAndLabels(in: dirtyRect) }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let text = textView, let layout = text.layoutManager, let container = text.textContainer else { return }
        layout.ensureLayout(for: container)
        let string = text.string as NSString
        var start = 0
        var line = 1
        while start <= string.length {
            let y: CGFloat
            if start < string.length {
                let glyph = layout.glyphIndexForCharacter(at: start)
                y = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + text.textContainerInset.height - (scrollView?.contentView.bounds.minY ?? 0)
            } else {
                let extra = layout.extraLineFragmentRect
                let baseY = extra.height > 0 ? extra.minY : layout.usedRect(for: container).maxY
                y = baseY + text.textContainerInset.height - (scrollView?.contentView.bounds.minY ?? 0)
            }
            if y > rect.maxY { break }
            if y + 20 >= rect.minY {
                let number = "\(line)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: Theme.secondary.withAlphaComponent(0.7)
                ]
                let width = number.size(withAttributes: attrs).width
                number.draw(at: NSPoint(x: 39 - width, y: y + 2), withAttributes: attrs)
            }
            if start == string.length { break }
            start = NSMaxRange(string.lineRange(for: NSRange(location: start, length: 0)))
            if start == string.length && !text.string.hasSuffix("\n") { break }
            line += 1
        }
    }
    deinit { NotificationCenter.default.removeObserver(self) }
}

@MainActor final class ToolToggleButton: QBSwitch {}

@MainActor final class ToolThumbnailView: NSImageView {
    override func draw(_ dirtyRect: NSRect) {
        ToolUI.wash.setFill()
        for row in 0..<Int(ceil(bounds.height / 8)) {
            for column in 0..<Int(ceil(bounds.width / 8)) where (row + column) % 2 == 0 {
                NSRect(x: CGFloat(column * 8), y: CGFloat(row * 8), width: 8, height: 8).fill()
            }
        }
        super.draw(dirtyRect)
    }
}
