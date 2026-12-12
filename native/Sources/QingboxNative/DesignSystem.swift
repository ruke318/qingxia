import AppKit

// MARK: - QBButton

@MainActor class QBButton: NSButton {
    enum Style {
        case primary
        case secondary
        case ghost
        case destructive
    }

    var style: Style = .secondary { didSet { needsDisplay = true } }
    var isSelectedState: Bool = false { didSet { needsDisplay = true } }
    var symbolName: String? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var symbolPointSize: CGFloat = 13 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var keycapText: String? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var controlHeight: CGFloat = 30 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var horizontalPadding: CGFloat = 11 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }

    private(set) var isHovered = false
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    init(
        title: String = "",
        symbolName: String? = nil,
        keycapText: String? = nil,
        style: Style = .secondary,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) {
        self.style = style
        self.symbolName = symbolName
        self.keycapText = keycapText
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        font = Theme.Font.control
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
        var width: CGFloat = horizontalPadding * 2
        var parts = 0
        if symbolName != nil {
            width += symbolPointSize + 2
            parts += 1
        }
        if !title.isEmpty {
            width += ceil((title as NSString).size(withAttributes: [.font: currentFont]).width)
            parts += 1
        }
        if let keycapText, !keycapText.isEmpty {
            let capWidth = ceil((keycapText as NSString).size(withAttributes: [.font: Theme.Font.keycap]).width) + 10
            width += capWidth
            parts += 1
        }
        if parts > 1 {
            width += CGFloat(parts - 1) * 5
        }
        return NSSize(width: max(controlHeight, width), height: controlHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Theme.accentPalette
        let alpha: CGFloat = isEnabled ? 1 : 0.42
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.button, yRadius: Theme.Radius.button)

        var fillColor: NSColor?
        var strokeColor: NSColor?
        var foregroundColor: NSColor
        var drawShadow = false

        switch style {
        case .primary:
            if isHighlighted {
                fillColor = palette.accentHover.blended(withFraction: 0.14, of: .black) ?? palette.accentHover
            } else if isHovered {
                fillColor = palette.accentHover
            } else {
                fillColor = palette.accent
            }
            foregroundColor = palette.onAccent
            drawShadow = isEnabled
        case .secondary:
            if isSelectedState {
                fillColor = isHovered ? palette.accentSoftHover : palette.selected
                strokeColor = palette.accentBorder
                foregroundColor = palette.accentText
            } else {
                fillColor = isHighlighted ? Theme.pressed : (isHovered ? Theme.surfaceL2Hover : Theme.surfaceL2)
                strokeColor = Theme.borderControl
                foregroundColor = Theme.ink
                drawShadow = isEnabled && !isHighlighted
            }
        case .ghost:
            if isSelectedState {
                fillColor = isHovered ? palette.accentSoftHover : palette.selected
                strokeColor = palette.accentBorder
                foregroundColor = palette.accentText
            } else if isHighlighted {
                fillColor = Theme.pressed
                foregroundColor = Theme.ink
            } else if isHovered {
                fillColor = Theme.hover
                foregroundColor = Theme.ink
            } else {
                foregroundColor = Theme.secondary
            }
        case .destructive:
            fillColor = isHighlighted ? Theme.dangerSoftHover : (isHovered ? Theme.dangerSoftHover : Theme.dangerSoft)
            strokeColor = Theme.dangerBorder
            foregroundColor = Theme.danger
        }

        if drawShadow {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = Theme.controlShadow
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2
            shadow.set()
            fillColor?.withAlphaComponent((fillColor?.alphaComponent ?? 1) * alpha).setFill()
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
        let fg = foregroundColor.withAlphaComponent(foregroundColor.alphaComponent * alpha)
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: currentFont, .foregroundColor: fg]
        let titleSize = title.isEmpty ? .zero : (title as NSString).size(withAttributes: titleAttrs)

        let symbolImg: NSImage? = symbolName.flatMap { name in
            let cfg = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
                .applying(.init(paletteColors: [fg]))
            return NSImage(systemSymbolName: name, accessibilityDescription: title.isEmpty ? name : title)?
                .withSymbolConfiguration(cfg)
        }
        let iconSize = symbolImg?.size ?? .zero

        let keycapFont = Theme.Font.keycap
        let baseKeycapColor = style == .primary ? palette.onAccent.withAlphaComponent(0.9) : Theme.secondary
        let keycapAttrs: [NSAttributedString.Key: Any] = [
            .font: keycapFont,
            .foregroundColor: baseKeycapColor.withAlphaComponent(baseKeycapColor.alphaComponent * alpha)
        ]
        let keycapTextSize = keycapText.map { ($0 as NSString).size(withAttributes: keycapAttrs) } ?? .zero
        let keycapBoxWidth: CGFloat = (keycapText?.isEmpty == false) ? ceil(keycapTextSize.width) + 10 : 0
        let keycapBoxHeight: CGFloat = 18

        var itemsWidth: CGFloat = 0
        var count = 0
        if symbolImg != nil { itemsWidth += iconSize.width; count += 1 }
        if !title.isEmpty { itemsWidth += titleSize.width; count += 1 }
        if keycapBoxWidth > 0 { itemsWidth += keycapBoxWidth; count += 1 }
        if count > 1 { itemsWidth += CGFloat(count - 1) * 5 }

        var x = round((bounds.width - itemsWidth) / 2)

        if let symbolImg {
            let y = round((bounds.height - iconSize.height) / 2)
            symbolImg.draw(in: NSRect(x: x, y: y, width: iconSize.width, height: iconSize.height))
            x += iconSize.width + 5
        }

        if !title.isEmpty {
            let y = round((bounds.height - titleSize.height) / 2)
            (title as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: titleAttrs)
            x += titleSize.width + 5
        }

        if let keycapText, !keycapText.isEmpty {
            let capRect = NSRect(x: x, y: round((bounds.height - keycapBoxHeight) / 2), width: keycapBoxWidth, height: keycapBoxHeight)
            let capPath = NSBezierPath(roundedRect: capRect, xRadius: Theme.Radius.keycap, yRadius: Theme.Radius.keycap)
            let capFill = style == .primary
                ? palette.onAccent.withAlphaComponent(0.16)
                : NSColor(white: 1, alpha: isHovered ? 0.85 : 0.68)
            capFill.setFill()
            capPath.fill()
            let capBorder = style == .primary
                ? palette.onAccent.withAlphaComponent(0.24)
                : Theme.borderControl
            capBorder.setStroke()
            capPath.lineWidth = 0.5
            capPath.stroke()
            (keycapText as NSString).draw(
                at: NSPoint(x: capRect.midX - keycapTextSize.width / 2, y: capRect.midY - keycapTextSize.height / 2),
                withAttributes: keycapAttrs
            )
        }
    }

    static func tintedImage(_ image: NSImage, color: NSColor) -> NSImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let copy = NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        copy.isTemplate = false
        return copy
    }
}

@MainActor final class QBShortcutPill: NSView {
    var text: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    override var intrinsicContentSize: NSSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.Font.captionNumeric]
        let size = (text as NSString).size(withAttributes: attrs)
        return NSSize(width: max(22, ceil(size.width) + 14), height: max(20, ceil(size.height) + 4))
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: Theme.Radius.keycap, yRadius: Theme.Radius.keycap)
        Theme.shortcutPillFill.setFill()
        path.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: Theme.Font.captionNumeric,
            .foregroundColor: Theme.secondary
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(
            at: NSPoint(x: round(bounds.midX - size.width / 2), y: round(bounds.midY - size.height / 2)),
            withAttributes: attrs
        )
    }
}

// MARK: - QBKeycap

@MainActor final class QBKeycap: NSView {
    var text: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var highlighted: Bool = false { didSet { needsDisplay = true } }

    init(_ text: String, highlighted: Bool = false) {
        self.text = text
        self.highlighted = highlighted
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    override var intrinsicContentSize: NSSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.Font.keycap]
        let size = (text as NSString).size(withAttributes: attrs)
        return NSSize(width: max(18, ceil(size.width) + 9), height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 4.5, yRadius: 4.5)
        let fill = highlighted
            ? Theme.accentPalette.accentSoft
            : NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.055)
        fill.setFill()
        path.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: Theme.Font.keycap,
            .foregroundColor: highlighted ? Theme.accentPalette.accentText : Theme.secondary
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(
            at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            withAttributes: attrs
        )
    }
}

// MARK: - QBSearchField

@MainActor final class QBSearchField: NSView, NSTextFieldDelegate {
    let textField = LauncherTextField()
    private let iconView = NSImageView()
    private let clearButton = QBButton(symbolName: "xmark.circle.fill", style: .ghost)
    private var isHovered = false
    private var isFocused = false
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    var onChange: ((String) -> Void)?
    var onSubmit: ((String) -> Void)?

    var stringValue: String {
        get { textField.stringValue }
        set {
            textField.stringValue = newValue
            clearButton.isHidden = newValue.isEmpty
        }
    }

    var placeholder: String = "搜索…" {
        didSet { updatePlaceholder() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.input

        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "搜索")?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = Theme.secondary

        textField.font = Theme.Font.secondary
        textField.textColor = Theme.ink
        textField.delegate = self
        updatePlaceholder()

        clearButton.symbolPointSize = 12
        clearButton.controlHeight = 20
        clearButton.horizontalPadding = 2
        clearButton.target = self
        clearButton.action = #selector(clearText)
        clearButton.isHidden = true

        addSubview(iconView)
        addSubview(textField)
        addSubview(clearButton)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        textField.translatesAutoresizingMaskIntoConstraints = false
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),

            textField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            textField.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -4),
            textField.topAnchor.constraint(equalTo: topAnchor),
            textField.bottomAnchor.constraint(equalTo: bottomAnchor),

            clearButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            clearButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 20),
            clearButton.heightAnchor.constraint(equalToConstant: 20)
        ])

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

    private func updatePlaceholder() {
        textField.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: textField.font ?? Theme.Font.secondary, .foregroundColor: Theme.tertiary]
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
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

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.input, yRadius: Theme.Radius.input)
        let fill = isFocused ? Theme.surfaceL2Focus : (isHovered ? Theme.surfaceL2Hover : Theme.surfaceL2)
        fill.setFill()
        path.fill()

        if isFocused {
            Theme.accentPalette.focus.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        } else {
            Theme.borderControl.setStroke()
            path.lineWidth = 0.75
            path.stroke()
        }
    }

    @objc private func clearText() {
        stringValue = ""
        onChange?("")
        window?.makeFirstResponder(textField)
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        isFocused = true
        if let editor = textField.currentEditor() as? NSTextView {
            editor.insertionPointColor = Theme.accent
        }
        needsDisplay = true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        isFocused = false
        needsDisplay = true
    }

    func controlTextDidChange(_ obj: Notification) {
        clearButton.isHidden = textField.stringValue.isEmpty
        onChange?(textField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSubmit?(textField.stringValue)
            return true
        }
        return false
    }
}

// MARK: - QBSegmented

@MainActor final class QBSegmented: NSView {
    var segments: [String] {
        didSet {
            if selectedIndex >= segments.count { selectedIndex = max(0, segments.count - 1) }
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }
    var selectedIndex: Int = 0 {
        didSet {
            if oldValue != selectedIndex { needsDisplay = true }
        }
    }
    var onChange: ((Int) -> Void)?

    private var hoveredIndex: Int?
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    init(segments: [String], selectedIndex: Int = 0) {
        self.segments = segments
        self.selectedIndex = selectedIndex
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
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

    override var intrinsicContentSize: NSSize {
        let padding: CGFloat = 2.5
        let widths = segmentWidths()
        return NSSize(width: widths.reduce(0, +) + padding * 2, height: 30)
    }

    private func segmentWidths() -> [CGFloat] {
        let font = Theme.Font.control
        return segments.map { title in
            max(48, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 20)
        }
    }

    private func segmentRects() -> [NSRect] {
        guard !segments.isEmpty else { return [] }
        let pad: CGFloat = 2.5
        let innerHeight = max(0, bounds.height - pad * 2)
        let natural = segmentWidths()
        let totalNatural = natural.reduce(0, +)
        let available = max(0, bounds.width - pad * 2)
        let scale = totalNatural > 0 ? available / totalNatural : 1
        var x = pad
        return natural.map { w in
            let width = w * scale
            let rect = NSRect(x: x, y: pad, width: width, height: innerHeight)
            x += width
            return rect
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let next = segmentRects().firstIndex { $0.contains(point) }
        if next != hoveredIndex {
            hoveredIndex = next
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = segmentRects().firstIndex(where: { $0.contains(point) }) else { return }
        if index != selectedIndex {
            selectedIndex = index
            onChange?(index)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: Theme.Radius.row, yRadius: Theme.Radius.row)
        Theme.hover.setFill()
        track.fill()
        Theme.border.setStroke()
        track.lineWidth = 0.5
        track.stroke()

        let rects = segmentRects()
        for (index, rect) in rects.enumerated() {
            let isSelected = index == selectedIndex
            if isSelected {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowColor = Theme.controlShadow
                shadow.shadowOffset = NSSize(width: 0, height: -1)
                shadow.shadowBlurRadius = 2.5
                shadow.set()
                Theme.surfaceL2Focus.setFill()
                let pill = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
                pill.fill()
                NSGraphicsContext.restoreGraphicsState()

                Theme.borderControl.setStroke()
                let pillBorder = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 6, yRadius: 6)
                pillBorder.lineWidth = 0.5
                pillBorder.stroke()
            } else if hoveredIndex == index {
                NSColor(white: 1, alpha: 0.35).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            }

            let font = isSelected ? NSFont.systemFont(ofSize: 12, weight: .semibold) : Theme.Font.control
            let color = isSelected ? Theme.accentPalette.accentText : (hoveredIndex == index ? Theme.ink : Theme.secondary)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let title = segments[index] as NSString
            let size = title.size(withAttributes: attrs)
            title.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
        }
    }
}

// MARK: - QBSwitch

@MainActor class QBSwitch: NSButton {
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.toggle)
        title = ""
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
    override var intrinsicContentSize: NSSize { NSSize(width: 30, height: 18) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func draw(_ rect: NSRect) {
        let alpha: CGFloat = isEnabled ? 1 : 0.45
        let track = NSRect(x: (bounds.width - 30) / 2, y: (bounds.height - 18) / 2, width: 30, height: 18)
        let trackColor: NSColor
        if state == .on {
            trackColor = isHovered ? Theme.accentPalette.accentHover : Theme.accentPalette.accent
        } else {
            trackColor = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: isHovered ? 0.26 : 0.18)
        }
        trackColor.withAlphaComponent(trackColor.alphaComponent * alpha).setFill()
        NSBezierPath(roundedRect: track, xRadius: 9, yRadius: 9).fill()

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 24 / 255, green: 32 / 255, blue: 44 / 255, alpha: 0.18)
        shadow.shadowOffset = NSSize(width: 0, height: -0.8)
        shadow.shadowBlurRadius = 2
        shadow.set()
        NSColor.white.withAlphaComponent(alpha).setFill()
        let knobX = track.minX + (state == .on ? 14 : 2)
        NSBezierPath(ovalIn: NSRect(x: knobX, y: track.minY + 2, width: 14, height: 14)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - QBHoverRowView

@MainActor class QBHoverRowView: NSTableRowView {
    var showsAccentIndicator: Bool = true
    var rowHorizontalInset: CGFloat = 4
    var rowVerticalInset: CGFloat = 2
    var rowCornerRadius: CGFloat = Theme.Radius.row
    private(set) var isHovered = false
    private var tracking: NSTrackingArea?
    private var accentObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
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

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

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

    override func drawBackground(in dirtyRect: NSRect) {
        guard isHovered, !isSelected else { return }
        let rect = bounds.insetBy(dx: rowHorizontalInset, dy: rowVerticalInset)
        Theme.hover.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rowCornerRadius, yRadius: rowCornerRadius).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: rowHorizontalInset, dy: rowVerticalInset)
        Theme.rowSelected.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rowCornerRadius, yRadius: rowCornerRadius).fill()
        if showsAccentIndicator {
            let indicatorHeight = max(12, rect.height - 16)
            let indicator = NSRect(
                x: rect.minX + 2,
                y: rect.minY + (rect.height - indicatorHeight) / 2,
                width: 3,
                height: indicatorHeight
            )
            Theme.accentPalette.accent.setFill()
            NSBezierPath(roundedRect: indicator, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

// MARK: - QBEmptyStateView

@MainActor final class QBEmptyStateView: NSView {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private var actionButton: QBButton?

    init(symbolName: String, title: String, subtitle: String? = nil, actionTitle: String? = nil, target: AnyObject? = nil, action: Selector? = nil) {
        super.init(frame: .zero)
        let cfg = NSImage.SymbolConfiguration(pointSize: 32, weight: .light)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = Theme.tertiary

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        titleLabel.textColor = Theme.ink
        titleLabel.alignment = .center

        subtitleLabel.stringValue = subtitle ?? ""
        subtitleLabel.font = Theme.Font.secondary
        subtitleLabel.textColor = Theme.secondary
        subtitleLabel.alignment = .center
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.isHidden = subtitle?.isEmpty ?? true

        var arranged: [NSView] = [iconView, titleLabel]
        if let subtitle, !subtitle.isEmpty { arranged.append(subtitleLabel) }
        if let actionTitle, !actionTitle.isEmpty {
            let btn = QBButton(title: actionTitle, style: .primary, target: target, action: action)
            actionButton = btn
            arranged.append(btn)
        }

        let stack = NSStackView(views: arranged)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
}
