import AppKit

// 搜索栏无边框输入控件，文字与编辑态光标在任意行高及字号切换下均精确垂直居中，光标跟随系统强调色。
@MainActor final class LauncherTextField: NSTextField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        cell = LauncherTextFieldCell(textCell: "")
        isBezeled = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
    }

    required init?(coder: NSCoder) { fatalError("不支持从归档加载") }

    override var font: NSFont? {
        didSet {
            if let editor = currentEditor() as? NSTextView, let font {
                editor.font = font
                if let storage = editor.textStorage, storage.length > 0 {
                    storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: storage.length))
                }
                var attrs = editor.typingAttributes
                attrs[.font] = font
                editor.typingAttributes = attrs
            }
            syncFieldEditorFrame()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncFieldEditorFrame()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        syncFieldEditorFrame()
    }

    override func layout() {
        super.layout()
        syncFieldEditorFrame()
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        syncFieldEditorFrame()
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted, let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = Theme.accent
            editor.selectedTextAttributes = [.backgroundColor: Theme.accentPalette.selection]
            syncFieldEditorFrame()
        }
        return accepted
    }

    func syncFieldEditorFrame() {
        guard let editor = currentEditor() as? NSTextView,
              let cell = cell as? LauncherTextFieldCell else { return }
        let target = cell.drawingRect(forBounds: bounds)
        guard target.width > 0, target.height > 0 else { return }
        if let clipView = editor.superview as? NSClipView, clipView.superview === self {
            if clipView.frame != target {
                clipView.frame = target
            }
            if abs(clipView.bounds.origin.y) > 0.5 {
                clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: 0))
            }
            editor.minSize = target.size
            if editor.maxSize.height < target.height {
                editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: max(target.height, editor.maxSize.height))
            }
            if let container = editor.textContainer, container.containerSize.height < target.height {
                container.containerSize = NSSize(width: container.containerSize.width, height: max(target.height, container.containerSize.height))
            }
            let targetWidth = max(target.width, editor.frame.width)
            if abs(editor.frame.height - target.height) > 0.5 || editor.frame.width < target.width - 0.5 {
                editor.setFrameSize(NSSize(width: targetWidth, height: target.height))
            }
            if abs(editor.frame.origin.y) > 0.5 {
                editor.setFrameOrigin(NSPoint(x: editor.frame.origin.x, y: 0))
            }
        } else if editor.superview === self {
            if editor.frame != target {
                editor.frame = target
            }
        }
    }

    func refreshAccentStyling() {
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = Theme.accent
            editor.selectedTextAttributes = [.backgroundColor: Theme.accentPalette.selection]
        }
    }
}

@MainActor final class LauncherTextFieldCell: NSTextFieldCell {
    private static let metricsLayoutManager = NSLayoutManager()

    private func centeredTextRect(forBounds bounds: NSRect) -> NSRect {
        var rect = super.drawingRect(forBounds: bounds)
        let singleLineBounds = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: rect.height)
        let measured = cellSize(forBounds: singleLineBounds).height
        let fontHeight = font.map { ceil(Self.metricsLayoutManager.defaultLineHeight(for: $0)) } ?? 0
        let height = min(rect.height, max(measured, fontHeight))
        rect.origin.y += (rect.height - height) / 2
        rect.size.height = height
        return rect
    }

    override func drawingRect(forBounds bounds: NSRect) -> NSRect {
        centeredTextRect(forBounds: bounds)
    }

    override func titleRect(forBounds bounds: NSRect) -> NSRect {
        centeredTextRect(forBounds: bounds)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: centeredTextRect(forBounds: rect), in: controlView, editor: editor, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: centeredTextRect(forBounds: rect), in: controlView, editor: editor, delegate: delegate, start: start, length: length)
    }
}
