import AppKit
import QingboxCore

@MainActor final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class LauncherHeader: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

@MainActor final class PluginBadgeCapsule: NSView {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")

    var titleText: String { titleLabel.stringValue }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = Theme.ink
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(iconView)
        addSubview(titleLabel)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    func configure(title: String, icon: NSImage?) {
        titleLabel.stringValue = title
        iconView.image = icon ?? PluginIcon.fallback
        invalidateIntrinsicContentSize()
        needsLayout = true
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = ceil(titleLabel.fittingSize.width)
        return NSSize(width: min(240, max(82, 10 + 16 + 6 + textWidth + 12)), height: 30)
    }

    override func layout() {
        super.layout()
        iconView.frame = NSRect(x: 10, y: round((bounds.height - 16) / 2), width: 16, height: 16)
        let textHeight: CGFloat = 17
        titleLabel.frame = NSRect(
            x: 31,
            y: round((bounds.height - textHeight) / 2),
            width: max(20, bounds.width - 41),
            height: textHeight
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.row, yRadius: Theme.Radius.row)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = Theme.controlShadow
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 2
        shadow.set()
        NSColor(white: 1, alpha: 0.72).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        Theme.borderControl.setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }
}

@MainActor private final class PluginSearchSlotView: NSView {
    private let iconView = NSImageView()
    private var isHovered = false
    private var isFocused = false
    private var tracking: NSTrackingArea?
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "搜索")?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = Theme.tertiary
        addSubview(iconView)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    func setFocused(_ focused: Bool) {
        guard isFocused != focused else { return }
        isFocused = focused
        iconView.contentTintColor = focused ? Theme.accent : Theme.tertiary
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        iconView.frame = NSRect(x: 9, y: round((bounds.height - 14) / 2), width: 14, height: 14)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.input, yRadius: Theme.Radius.input)
        let fill = isFocused ? Theme.surfaceL2Focus : (isHovered ? Theme.surfaceL2Hover : NSColor(white: 1, alpha: 0.52))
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
}

@MainActor final class LauncherFooterBar: NSView {
    private let topLine = NSView()
    private let leftStack = NSStackView()
    private let rightStack = NSStackView()
    private let revealPair: NSView

    override init(frame frameRect: NSRect) {
        revealPair = Self.makeHint(key: "⌘↵", label: "访达")
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.surfaceL1.cgColor

        topLine.wantsLayer = true
        topLine.layer?.backgroundColor = Theme.border.cgColor
        addSubview(topLine)

        leftStack.orientation = .horizontal
        leftStack.alignment = .centerY
        leftStack.spacing = 14
        leftStack.addArrangedSubview(Self.makeHint(key: "↑↓", label: "切换"))
        leftStack.addArrangedSubview(Self.makeHint(key: "↵", label: "打开"))
        leftStack.addArrangedSubview(Self.makeHint(key: "Tab", label: "补全"))
        revealPair.isHidden = true
        leftStack.addArrangedSubview(revealPair)

        rightStack.orientation = .horizontal
        rightStack.alignment = .centerY
        rightStack.spacing = 10
        rightStack.addArrangedSubview(Self.makeHint(key: "Esc", label: "隐藏"))

        addSubview(leftStack)
        addSubview(rightStack)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    func update(showReveal: Bool) {
        revealPair.isHidden = !showReveal
        needsLayout = true
    }

    private static func makeHint(key: String, label: String) -> NSView {
        let cap = QBKeycap(key)
        let text = NSTextField(labelWithString: label)
        text.font = Theme.Font.caption
        text.textColor = Theme.secondary
        let stack = NSStackView(views: [cap, text])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        return stack
    }

    override func layout() {
        super.layout()
        topLine.frame = NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
        let leftSize = leftStack.fittingSize
        let rightSize = rightStack.fittingSize
        leftStack.frame = NSRect(x: 16, y: round((bounds.height - leftSize.height) / 2), width: leftSize.width, height: leftSize.height)
        rightStack.frame = NSRect(x: max(16, bounds.width - rightSize.width - 16), y: round((bounds.height - rightSize.height) / 2), width: rightSize.width, height: rightSize.height)
    }
}

@MainActor final class LauncherNoticeCapsule: NSView {
    enum Tone {
        case neutral
        case error
    }

    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var tone: Tone = .neutral

    var message: String { label.stringValue }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.font = Theme.Font.control
        label.lineBreakMode = .byTruncatingTail
        addSubview(iconView)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    func configure(_ text: String, tone: Tone) {
        self.tone = tone
        label.stringValue = text
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        let symbol = tone == .error ? "exclamationmark.circle.fill" : "magnifyingglass"
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = tone == .error ? Theme.danger : Theme.secondary
        label.textColor = tone == .error ? Theme.danger : Theme.secondary
        needsLayout = true
        needsDisplay = true
    }

    func fittingWidth(maxWidth: CGFloat) -> CGFloat {
        let textWidth = ceil((label.stringValue as NSString).size(withAttributes: [.font: label.font!]).width)
        return min(maxWidth, max(120, 12 + 16 + 7 + textWidth + 14))
    }

    override func layout() {
        super.layout()
        iconView.frame = NSRect(x: 12, y: round((bounds.height - 16) / 2), width: 16, height: 16)
        let textHeight: CGFloat = 17
        label.frame = NSRect(x: 34, y: round((bounds.height - textHeight) / 2), width: max(20, bounds.width - 46), height: textHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.row, yRadius: Theme.Radius.row)
        (tone == .error ? Theme.dangerSoft : Theme.surfaceL2).setFill()
        path.fill()
        (tone == .error ? Theme.dangerBorder : Theme.borderControl).setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }
}

@MainActor private final class KindBadgePill: NSView {
    private let text: String

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }

    override var intrinsicContentSize: NSSize {
        let size = (text as NSString).size(withAttributes: [.font: Theme.Font.caption])
        return NSSize(width: ceil(size.width) + 12, height: 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.keycap, yRadius: Theme.Radius.keycap)
        NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.045).setFill()
        path.fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: Theme.secondary
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}

@MainActor final class LauncherController: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let searchHeaderHeight: CGFloat = 64
    static let pluginHeaderHeight: CGFloat = 56
    static let footerHeight: CGFloat = 36
    static let sectionRowHeight: CGFloat = 26
    static let entryRowHeight: CGFloat = 56

    enum RowItem: Equatable {
        case section(String)
        case entry(SearchEntry)
    }

    let panel: LauncherPanel
    private let search = LauncherTextField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let body = NSView()
    private let header = LauncherHeader()
    private let searchIcon = NSImageView()
    private let settingsButton = QBButton(symbolName: "gearshape", style: .ghost)
    private let backButton = QBButton(title: "返回", symbolName: "chevron.left", style: .ghost)
    private let pluginCapsule = PluginBadgeCapsule()
    private let pluginSearchSlot = PluginSearchSlotView()
    private let fullscreenButton = QBButton(title: "全屏", symbolName: "arrow.up.left.and.arrow.down.right", keycapText: "⌘⌃F", style: .ghost)
    private let pluginSettingsButton = QBButton(title: "设置", symbolName: "gearshape", keycapText: "⌘,", style: .ghost)
    private let contentDivider = NSView()
    private let footerBar = LauncherFooterBar()
    private let noticeCapsule = LauncherNoticeCapsule()

    private let service = SearchService()
    private let icons = NSCache<NSString, NSImage>()
    private var results: [SearchEntry] = []
    private(set) var rows: [RowItem] = []
    private var content: NSViewController?
    private var monitor: Any?
    private var accentObserver: NSObjectProtocol?
    private var restoreFrame: NSRect?
    private var presentedAt: TimeInterval = 0
    private var sheetLevel: NSWindow.Level?
    private var focusGeneration: UInt64 = 0
    private var pluginCommandToResume: String?
    private var activeNoticeMessage: String?
    private var activeNoticeTone: LauncherNoticeCapsule.Tone = .neutral
    private var currentQuery: String = ""

    var commands: [SearchEntry] = []
    var commandIcons: [String: NSImage] = [:]
    var commandShortcuts: [String: String] = [:]
    var onCommand: ((String) -> Void)?
    var onSettings: (() -> Void)?
    var onDiagnostic: ((String) -> Void)?
    var onDismiss: (() -> Void)?
    var isRecordingShortcut: (() -> Bool)?
    var isFocusRecoveryBlocked: (() -> Bool)?
    var fullscreenShortcut: String? = "Super+Control+F" {
        didSet { updateFullscreenButtonAppearance() }
    }
    var isVisible: Bool { panel.isVisible }

    override init() {
        panel = LauncherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: Self.searchHeaderHeight),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.title = "轻匣"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.appearance = NSAppearance(named: .aqua)

        let surface = Theme.surface(frame: NSRect(x: 0, y: 0, width: 900, height: Self.searchHeaderHeight))
        panel.contentView = surface.container
        surface.content.addSubview(header)
        surface.content.addSubview(body)
        surface.content.addSubview(footerBar)
        surface.content.addSubview(noticeCapsule)
        surface.content.addSubview(contentDivider)

        header.wantsLayer = true
        contentDivider.wantsLayer = true
        contentDivider.layer?.backgroundColor = Theme.border.cgColor

        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "搜索")
        searchIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        searchIcon.contentTintColor = Theme.secondary

        search.font = Theme.Font.search
        search.delegate = self
        search.textColor = Theme.ink
        updateSearchFieldStyle(inPluginMode: false)

        settingsButton.symbolPointSize = 15
        settingsButton.controlHeight = 32
        settingsButton.horizontalPadding = 8
        settingsButton.toolTip = "设置与插件 (⌘,)"
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)

        backButton.symbolPointSize = 11.5
        backButton.controlHeight = 30
        backButton.horizontalPadding = 8
        backButton.toolTip = "返回搜索 (Esc)"
        backButton.target = self
        backButton.action = #selector(goBack)

        pluginSearchSlot.onClick = { [weak self] in
            guard let self else { return }
            self.panel.makeFirstResponder(self.search)
        }

        fullscreenButton.symbolPointSize = 11.5
        fullscreenButton.controlHeight = 30
        fullscreenButton.horizontalPadding = 8
        fullscreenButton.toolTip = "切换全屏"
        fullscreenButton.target = self
        fullscreenButton.action = #selector(toggleFullscreen)
        updateFullscreenButtonAppearance()

        pluginSettingsButton.symbolPointSize = 11.5
        pluginSettingsButton.controlHeight = 30
        pluginSettingsButton.horizontalPadding = 8
        pluginSettingsButton.toolTip = "设置与插件 (⌘,)"
        pluginSettingsButton.target = self
        pluginSettingsButton.action = #selector(openSettings)

        header.addSubview(searchIcon)
        header.addSubview(backButton)
        header.addSubview(pluginCapsule)
        header.addSubview(pluginSearchSlot)
        // search 始终位于 header 层级且在 pluginSearchSlot 之上，模式切换时不重挂视图避免丢失焦点。
        header.addSubview(search)
        header.addSubview(settingsButton)
        header.addSubview(fullscreenButton)
        header.addSubview(pluginSettingsButton)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
        table.addTableColumn(column)
        table.headerView = nil
        table.intercellSpacing = .zero
        table.delegate = self
        table.dataSource = self
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.target = self
        table.action = #selector(openSelected)

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        body.addSubview(scroll)
        scroll.autoresizingMask = [.width, .height]

        icons.countLimit = 128

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }

        accentObserver = NotificationCenter.default.addObserver(
            forName: Theme.accentDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshAccentStyling() }
        }

        service.refreshApplications()
        layout()
    }

    private func refreshAccentStyling() {
        search.refreshAccentStyling()
        let selectedRow = table.selectedRow
        if !rows.isEmpty {
            table.reloadData()
            if selectedRow >= 0, rows.indices.contains(selectedRow) {
                table.selectRowIndexes(IndexSet(integer: selectedRow), byExtendingSelection: false)
            }
        }
        header.needsDisplay = true
        footerBar.needsDisplay = true
    }

    private func updateSearchFieldStyle(inPluginMode: Bool) {
        let font: NSFont = inPluginMode ? .systemFont(ofSize: 13, weight: .regular) : Theme.Font.search
        let placeholder = inPluginMode ? "输入以切回全局搜索…" : "搜索插件、应用、文件或目录…"
        search.font = font
        search.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: font, .foregroundColor: Theme.tertiary]
        )
    }

    private func updateFullscreenButtonAppearance() {
        let isFullscreen = restoreFrame != nil
        fullscreenButton.title = isFullscreen ? "还原" : "全屏"
        fullscreenButton.symbolName = isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        if let shortcut = fullscreenShortcut, let binding = try? ShortcutBinding(shortcut) {
            fullscreenButton.keycapText = binding.display.replacingOccurrences(of: " ", with: "")
        } else {
            fullscreenButton.keycapText = nil
        }
    }

    private func resolvePluginIdentity(controller: NSViewController, commandID: String?) -> (String, NSImage) {
        let matched = commandID.flatMap { id in commands.first(where: { $0.id == id }) }
        let title: String
        if let matched {
            title = matched.title
        } else if controller is ClipboardViewController {
            title = "剪贴板"
        } else if controller is HostsViewController {
            title = "Hosts 切换"
        } else if controller is FormatterViewController {
            title = "格式化编辑器"
        } else {
            title = "插件"
        }

        let icon: NSImage
        if let commandID, let img = commandIcons[commandID] {
            icon = img
        } else if controller is ClipboardViewController {
            icon = PluginIcon.builtin("clipboard-history") ?? PluginIcon.fallback
        } else if controller is HostsViewController {
            icon = PluginIcon.builtin("hosts-switch") ?? PluginIcon.fallback
        } else if controller is FormatterViewController {
            icon = PluginIcon.builtin("json-tools") ?? PluginIcon.fallback
        } else {
            icon = PluginIcon.fallback
        }
        return (title, icon)
    }

    func showLauncher() {
        pluginCommandToResume = nil
        focusGeneration &+= 1
        dismissSheet()
        activeNoticeMessage = nil
        if content != nil {
            onDismiss?()
            content = nil
            body.subviews.forEach { $0.removeFromSuperview() }
            body.addSubview(scroll)
        }
        search.isEditable = true
        updateSearchFieldStyle(inPluginMode: false)
        positionOnPointerScreen(height: Self.searchHeaderHeight)
        restoreFrame = nil
        updateFullscreenButtonAppearance()
        presentedAt = ProcessInfo.processInfo.systemUptime
        panel.initialFirstResponder = search
        layout()
        NSApp.unhideWithoutActivation()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        restoreSearchFocus(selectAll: true, reason: "唤起")
        scheduleFocusRecovery()
        query()
    }

    func reopen() {
        if isVisible {
            focus()
        } else if let id = pluginCommandToResume,
                  commands.contains(where: { $0.id == id }), let onCommand {
            onCommand(id)
        } else {
            showLauncher()
        }
    }

    func show(_ controller: NSViewController, pluginCommandID: String? = nil) {
        focusGeneration &+= 1
        panel.initialFirstResponder = nil
        dismissSheet()
        activeNoticeMessage = nil
        if content != nil { onDismiss?() }
        pluginCommandToResume = pluginCommandID
        service.cancel()
        content = controller
        body.subviews.forEach { $0.removeFromSuperview() }
        body.addSubview(controller.view)
        search.isEditable = true

        let isSettings = controller is SettingsController
        if !isSettings {
            let (title, icon) = resolvePluginIdentity(controller: controller, commandID: pluginCommandID)
            pluginCapsule.configure(title: title, icon: icon)
            search.stringValue = ""
            currentQuery = ""
            updateSearchFieldStyle(inPluginMode: true)
        }

        if isVisible {
            resize(height: 670)
        } else {
            restoreFrame = nil
            updateFullscreenButtonAppearance()
            positionOnPointerScreen(height: 670)
            layout()
            NSApp.unhideWithoutActivation()
        }
        presentedAt = ProcessInfo.processInfo.systemUptime
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(controller.view)
    }

    private func positionOnPointerScreen(height: CGFloat) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let width = max(480, min(900, (screen.visibleFrame.width - 48).rounded()))
        let top = screen.visibleFrame.minY + screen.visibleFrame.height * 2 / 3 + 32
        let bottom = height > Self.searchHeaderHeight ? max(top - height, screen.visibleFrame.minY + 8) : top - height
        panel.setFrame(NSRect(x: screen.visibleFrame.midX - width / 2, y: bottom, width: width, height: height), display: false)
    }

    func focus() {
        focusGeneration &+= 1
        presentedAt = ProcessInfo.processInfo.systemUptime
        NSApp.unhideWithoutActivation()
        panel.orderFrontRegardless()
        if let sheet = panel.attachedSheet {
            var target: NSWindow = sheet
            while let child = target.attachedSheet { target = child }
            target.orderFrontRegardless()
            target.makeKeyAndOrderFront(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
            if content == nil { restoreSearchFocus(selectAll: false, reason: "重新聚焦") }
        }
        scheduleFocusRecovery()
    }

    private func restoreSearchFocus(selectAll: Bool, reason: String) {
        guard content == nil, panel.isVisible, panel.attachedSheet == nil, sheetLevel == nil, NSApp.modalWindow == nil else { return }
        search.isEditable = true
        search.isSelectable = true
        if !panel.isKeyWindow { panel.orderFrontRegardless(); panel.makeKeyAndOrderFront(nil) }
        let editing = search.currentEditor().map { panel.firstResponder === $0 } ?? false
        var accepted = editing
        if !editing { accepted = panel.makeFirstResponder(search) }
        if selectAll && accepted { search.selectText(nil) }
        search.refreshAccentStyling()
        let responder = panel.firstResponder.map { String(describing: type(of: $0)) } ?? "无"
        onDiagnostic?("搜索焦点\(reason)：窗口键盘 \(panel.isKeyWindow)，文本编辑器 \(search.currentEditor() != nil)，响应者 \(responder)，恢复成功 \(accepted)")
    }

    private func scheduleFocusRecovery() {
        let generation = focusGeneration
        let recover: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.focusGeneration == generation, self.panel.isVisible, self.content == nil, self.panel.attachedSheet == nil, self.sheetLevel == nil, NSApp.modalWindow == nil, self.isFocusRecoveryBlocked?() != true else { return }
            if let keyWindow = NSApp.keyWindow, keyWindow !== self.panel { return }
            if self.panel.isKeyWindow, let editor = self.search.currentEditor(), self.panel.firstResponder === editor { return }
            self.restoreSearchFocus(selectAll: false, reason: "过渡期复查")
        }
        DispatchQueue.main.async(execute: recover)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: recover)
    }

    private func dismissSheet() {
        func dismiss(_ parent: NSWindow) {
            guard let sheet = parent.attachedSheet else { return }
            dismiss(sheet)
            parent.endSheet(sheet, returnCode: .cancel)
        }
        dismiss(panel)
    }

    func hide() {
        focusGeneration &+= 1
        onDiagnostic?("主面板收起，附属弹窗 \(panel.attachedSheet != nil)")
        dismissSheet()
        panel.orderOut(nil)
        service.cancel()
        onDismiss?()
        content = nil
        body.subviews.forEach { $0.removeFromSuperview() }
        body.addSubview(scroll)
        results = []
        rows = []
        activeNoticeMessage = nil
        table.reloadData()
        icons.removeAllObjects()
    }

    func showNotice(_ message: String) {
        if !isVisible { showLauncher() }
        activeNoticeMessage = message
        activeNoticeTone = .error
        noticeCapsule.configure(message, tone: .error)
        resize(height: max(118, panel.frame.height))
    }

    @objc func toggleFullscreen() {
        guard content != nil else { return }
        if let restoreFrame {
            panel.setFrame(restoreFrame, display: true)
            self.restoreFrame = nil
        } else if let screen = panel.screen {
            restoreFrame = panel.frame
            panel.setFrame(screen.visibleFrame.insetBy(dx: 12, dy: 12), display: true)
        }
        updateFullscreenButtonAppearance()
        layout()
    }

    func resize(height: CGFloat) {
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        if let screen = panel.screen {
            frame.origin.y = max(frame.origin.y, screen.visibleFrame.minY + 8)
        }
        panel.setFrame(frame, display: true)
        layout()
    }

    func layout() {
        let size = panel.contentView?.bounds.size ?? .zero
        let isSettings = content is SettingsController
        let isPlugin = content != nil && !isSettings

        header.isHidden = isSettings
        if isSettings {
            contentDivider.isHidden = true
            footerBar.isHidden = true
            noticeCapsule.isHidden = true
            body.frame = NSRect(origin: .zero, size: size)
            content?.view.frame = body.bounds
            content?.view.autoresizingMask = [.width, .height]
            return
        }

        if isPlugin {
            let headerH = Self.pluginHeaderHeight
            header.frame = NSRect(x: 0, y: size.height - headerH, width: size.width, height: headerH)
            header.layer?.backgroundColor = Theme.surfaceL1.cgColor

            searchIcon.isHidden = true
            settingsButton.isHidden = true
            backButton.isHidden = false
            pluginCapsule.isHidden = false
            pluginSearchSlot.isHidden = false
            fullscreenButton.isHidden = false
            pluginSettingsButton.isHidden = false

            let controlY = round((headerH - 30) / 2)
            let padX: CGFloat = 14
            let gap: CGFloat = 8

            let backW = ceil(backButton.intrinsicContentSize.width)
            backButton.frame = NSRect(x: padX, y: controlY, width: backW, height: 30)

            let capsuleW = ceil(pluginCapsule.intrinsicContentSize.width)
            let capsuleX = backButton.frame.maxX + gap
            pluginCapsule.frame = NSRect(x: capsuleX, y: controlY, width: capsuleW, height: 30)

            let settingsW = ceil(pluginSettingsButton.intrinsicContentSize.width)
            let fullscreenW = ceil(fullscreenButton.intrinsicContentSize.width)
            pluginSettingsButton.frame = NSRect(x: size.width - padX - settingsW, y: controlY, width: settingsW, height: 30)
            fullscreenButton.frame = NSRect(x: pluginSettingsButton.frame.minX - 6 - fullscreenW, y: controlY, width: fullscreenW, height: 30)

            let slotMinX = pluginCapsule.frame.maxX + 10
            let slotMaxX = fullscreenButton.frame.minX - 10
            let slotWidth = max(120, slotMaxX - slotMinX)
            pluginSearchSlot.frame = NSRect(x: slotMinX, y: controlY, width: slotWidth, height: 30)
            search.frame = NSRect(x: slotMinX + 28, y: controlY, width: max(80, slotWidth - 36), height: 30)

            contentDivider.isHidden = false
            contentDivider.frame = NSRect(x: 0, y: size.height - headerH - 1, width: size.width, height: 1)

            footerBar.isHidden = true
            noticeCapsule.isHidden = true

            body.frame = NSRect(x: 0, y: 0, width: size.width, height: max(0, size.height - headerH - 1))
            content?.view.frame = body.bounds
            content?.view.autoresizingMask = [.width, .height]
            return
        }

        // 搜索态（64pt 顶栏 + 可选结果列表 + 36pt 键帽底栏 / 独立轻胶囊提示）
        let headerH = Self.searchHeaderHeight
        header.frame = NSRect(x: 0, y: size.height - headerH, width: size.width, height: headerH)
        header.layer?.backgroundColor = NSColor.clear.cgColor

        searchIcon.isHidden = false
        settingsButton.isHidden = false
        backButton.isHidden = true
        pluginCapsule.isHidden = true
        pluginSearchSlot.isHidden = true
        fullscreenButton.isHidden = true
        pluginSettingsButton.isHidden = true

        searchIcon.frame = NSRect(x: 18, y: round((headerH - 22) / 2), width: 22, height: 22)
        settingsButton.frame = NSRect(x: size.width - 48, y: round((headerH - 32) / 2), width: 32, height: 32)
        search.frame = NSRect(x: 50, y: 0, width: max(120, size.width - 108), height: headerH)

        let hasResults = !rows.isEmpty
        let hasNotice = activeNoticeMessage?.isEmpty == false
        let showFooter = hasResults || (hasNotice && activeNoticeTone == .neutral)

        contentDivider.isHidden = !(hasResults || hasNotice)
        contentDivider.frame = NSRect(x: 0, y: size.height - headerH - 1, width: size.width, height: 1)

        footerBar.isHidden = !showFooter
        footerBar.frame = showFooter ? NSRect(x: 0, y: 0, width: size.width, height: Self.footerHeight) : .zero

        if hasNotice && !hasResults {
            let areaBottom: CGFloat = showFooter ? Self.footerHeight : 0
            let areaHeight = max(0, size.height - headerH - 1 - areaBottom)
            let pillW = noticeCapsule.fittingWidth(maxWidth: max(160, size.width - 40))
            let pillH: CGFloat = 34
            noticeCapsule.isHidden = false
            noticeCapsule.frame = NSRect(
                x: round((size.width - pillW) / 2),
                y: areaBottom + round((areaHeight - pillH) / 2),
                width: pillW,
                height: pillH
            )
            body.frame = .zero
        } else {
            noticeCapsule.isHidden = true
            let bodyBottom = showFooter ? Self.footerHeight : 0
            let bodyHeight = max(0, size.height - headerH - 1 - bodyBottom - 4)
            body.frame = NSRect(x: 6, y: bodyBottom + 2, width: max(0, size.width - 12), height: bodyHeight)
        }
        scroll.frame = body.bounds
        table.tableColumns.first?.width = max(100, scroll.contentSize.width)
    }

    func windowWillBeginSheet(_ notification: Notification) {
        focusGeneration &+= 1
        if sheetLevel == nil { sheetLevel = panel.level; panel.level = .floating }
    }

    func windowDidEndSheet(_ notification: Notification) {
        if let sheetLevel { panel.level = sheetLevel; self.sheetLevel = nil }
        if panel.isVisible { focus() }
    }

    func windowDidResignKey(_ notification: Notification) {
        onDiagnostic?("主面板失去键盘焦点，应用激活 \(NSApp.isActive)，附属弹窗 \(panel.attachedSheet != nil)，其他键盘窗口 \(NSApp.keyWindow != nil)")
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible, !self.panel.isKeyWindow, self.panel.attachedSheet == nil, self.sheetLevel == nil, NSApp.modalWindow == nil, NSApp.keyWindow == nil else { return }
            if ProcessInfo.processInfo.systemUptime - self.presentedAt < 0.6 {
                guard self.isFocusRecoveryBlocked?() != true else { return }
                if self.content == nil {
                    self.restoreSearchFocus(selectAll: false, reason: "唤起过渡")
                } else {
                    self.panel.makeKeyAndOrderFront(nil)
                    self.panel.orderFrontRegardless()
                }
                return
            }
            guard !NSApp.isActive else { return }
            self.hide()
        }
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        if content != nil { pluginSearchSlot.setFocused(true) }
        search.refreshAccentStyling()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        pluginSearchSlot.setFocused(false)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (search.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        if content != nil {
            pluginCommandToResume = nil
            focusGeneration &+= 1
            onDismiss?()
            content = nil
            body.subviews.forEach { $0.removeFromSuperview() }
            body.addSubview(scroll)
            updateSearchFieldStyle(inPluginMode: false)
            pluginSearchSlot.setFocused(false)
            panel.initialFirstResponder = search
            layout()
            restoreSearchFocus(selectAll: false, reason: "插件页开始搜索")
        }
        query()
    }

    static func groupedRows(from entries: [SearchEntry]) -> [RowItem] {
        var order: [SearchEntry.Kind] = []
        var buckets: [SearchEntry.Kind: [SearchEntry]] = [:]
        for item in entries {
            if buckets[item.kind] == nil { order.append(item.kind) }
            buckets[item.kind, default: []].append(item)
        }
        var output: [RowItem] = []
        for kind in order {
            guard let items = buckets[kind], !items.isEmpty else { continue }
            output.append(.section(sectionTitle(for: kind)))
            output.append(contentsOf: items.map { .entry($0) })
        }
        return output
    }

    private static func sectionTitle(for kind: SearchEntry.Kind) -> String {
        switch kind {
        case .command: return "插件与命令"
        case .application: return "应用程序"
        case .directory: return "目录"
        case .file: return "文件"
        }
    }

    private static func kindBadgeTitle(for kind: SearchEntry.Kind) -> String {
        switch kind {
        case .command: return "插件"
        case .application: return "应用"
        case .directory: return "目录"
        case .file: return "文件"
        }
    }

    static func highlightedTitle(_ title: String, query: String, palette: Theme.AccentPalette? = nil) -> NSAttributedString {
        let resolvedPalette = palette ?? Theme.accentPalette
        let result = NSMutableAttributedString(
            string: title,
            attributes: [.font: Theme.Font.rowTitle, .foregroundColor: Theme.ink]
        )
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~/") else { return result }
        let nsTitle = title as NSString
        var searchRange = NSRange(location: 0, length: nsTitle.length)
        while searchRange.length > 0 {
            let found = nsTitle.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
            guard found.location != NSNotFound, found.length > 0 else { break }
            result.addAttributes([
                .foregroundColor: resolvedPalette.accentText,
                .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold)
            ], range: found)
            let nextLocation = NSMaxRange(found)
            searchRange = NSRange(location: nextLocation, length: nsTitle.length - nextLocation)
        }
        return result
    }

    private func firstSelectableRow() -> Int? {
        rows.firstIndex { if case .entry = $0 { return true }; return false }
    }

    private func nextSelectableRow(from current: Int, delta: Int) -> Int? {
        guard !rows.isEmpty else { return nil }
        var idx = current + delta
        while rows.indices.contains(idx) {
            if case .entry = rows[idx] { return idx }
            idx += delta
        }
        return current >= 0 && rows.indices.contains(current) ? current : firstSelectableRow()
    }

    private func selectedEntry() -> SearchEntry? {
        let row = table.selectedRow
        guard rows.indices.contains(row), case .entry(let item) = rows[row] else { return nil }
        return item
    }

    private func updateFooterForSelection() {
        if let entry = selectedEntry() {
            footerBar.update(showReveal: entry.kind != .command)
        } else {
            footerBar.update(showReveal: false)
        }
    }

    func applySearchResults(_ items: [SearchEntry], query text: String, message: String? = nil) {
        currentQuery = text
        results = items
        rows = Self.groupedRows(from: items)
        table.reloadData()
        if let first = firstSelectableRow() {
            table.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        updateFooterForSelection()

        if let message, !message.isEmpty {
            activeNoticeMessage = message
            activeNoticeTone = .error
            noticeCapsule.configure(message, tone: .error)
            resize(height: 152)
            return
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            activeNoticeMessage = nil
            resize(height: Self.searchHeaderHeight)
        } else if rows.isEmpty {
            activeNoticeMessage = "没有找到与「\(trimmed)」匹配的结果"
            activeNoticeTone = .neutral
            noticeCapsule.configure(activeNoticeMessage!, tone: .neutral)
            resize(height: Self.searchHeaderHeight + 52 + Self.footerHeight)
        } else {
            activeNoticeMessage = nil
            let listHeight = rows.reduce(CGFloat(0)) { acc, item in
                switch item {
                case .section: return acc + Self.sectionRowHeight
                case .entry: return acc + Self.entryRowHeight
                }
            }
            let total = Self.searchHeaderHeight + 1 + 8 + listHeight + Self.footerHeight
            resize(height: min(596, total))
        }
    }

    private func query() {
        guard content == nil else { return }
        activeNoticeMessage = nil
        let text = search.stringValue
        service.search(text, commands: commands) { [weak self] items, message in
            guard let self, self.content == nil else { return }
            self.applySearchResults(items, query: text, message: message)
        }
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.indices.contains(row) else { return Self.entryRowHeight }
        switch rows[row] {
        case .section: return Self.sectionRowHeight
        case .entry: return Self.entryRowHeight
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        if case .entry = rows[row] { return true }
        return false
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateFooterForSelection()
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard rows.indices.contains(row), case .entry = rows[row] else { return NSTableRowView() }
        let rowView = QBHoverRowView()
        rowView.showsAccentIndicator = true
        rowView.rowHorizontalInset = 6
        rowView.rowVerticalInset = 2
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .section(let heading):
            let cell = NSTableCellView()
            let label = NSTextField(labelWithString: heading)
            label.font = Theme.Font.sectionHeader
            label.textColor = Theme.secondary
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -16),
                label.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -4)
            ])
            return cell

        case .entry(let item):
            let cell = NSTableCellView()

            // 图标背板
            let iconContainer = NSView()
            iconContainer.translatesAutoresizingMaskIntoConstraints = false
            let image = NSImageView()
            image.imageScaling = .scaleProportionallyUpOrDown
            image.translatesAutoresizingMaskIntoConstraints = false
            let iconSize: CGFloat
            if item.kind == .command {
                iconContainer.wantsLayer = true
                iconContainer.layer?.cornerRadius = Theme.Radius.row
                iconContainer.layer?.backgroundColor = NSColor(white: 1, alpha: 0.72).cgColor
                iconContainer.layer?.borderWidth = 0.5
                iconContainer.layer?.borderColor = Theme.borderControl.cgColor
                iconSize = 22
                image.image = commandIcons[item.id] ?? PluginIcon.fallback
            } else {
                iconSize = 32
                if let cached = icons.object(forKey: item.id as NSString) {
                    image.image = cached
                } else {
                    let loaded = NSWorkspace.shared.icon(forFile: item.id)
                    icons.setObject(loaded, forKey: item.id as NSString)
                    image.image = loaded
                }
            }
            iconContainer.addSubview(image)
            cell.addSubview(iconContainer)

            // 右侧快捷键键帽 + 类别胶囊（AutoLayout 右对齐）
            var accessories: [NSView] = []
            if item.kind == .command, let shortcutDisplay = commandShortcuts[item.id], !shortcutDisplay.isEmpty {
                let compact = shortcutDisplay.replacingOccurrences(of: " ", with: "")
                accessories.append(QBKeycap(compact))
            } else if item.kind == .directory {
                accessories.append(QBKeycap("Tab"))
            }
            let kindPill = KindBadgePill(Self.kindBadgeTitle(for: item.kind))
            kindPill.setContentHuggingPriority(.required, for: .horizontal)
            kindPill.setContentCompressionResistancePriority(.required, for: .horizontal)
            accessories.append(kindPill)

            let rightStack = NSStackView(views: accessories)
            rightStack.orientation = .horizontal
            rightStack.alignment = .centerY
            rightStack.spacing = 6
            rightStack.translatesAutoresizingMaskIntoConstraints = false
            rightStack.setContentHuggingPriority(.required, for: .horizontal)
            rightStack.setContentCompressionResistancePriority(.required, for: .horizontal)
            cell.addSubview(rightStack)

            let title = NSTextField(labelWithString: "")
            title.attributedStringValue = Self.highlightedTitle(item.title, query: currentQuery)
            title.lineBreakMode = .byTruncatingTail
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            title.translatesAutoresizingMaskIntoConstraints = false

            let subtitle = NSTextField(labelWithString: item.subtitle)
            subtitle.font = Theme.Font.secondary
            subtitle.textColor = Theme.secondary
            subtitle.lineBreakMode = .byTruncatingMiddle
            subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            subtitle.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(title)
            cell.addSubview(subtitle)

            NSLayoutConstraint.activate([
                iconContainer.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 16),
                iconContainer.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iconContainer.widthAnchor.constraint(equalToConstant: 36),
                iconContainer.heightAnchor.constraint(equalToConstant: 36),

                image.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
                image.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: iconSize),
                image.heightAnchor.constraint(equalToConstant: iconSize),

                rightStack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -16),
                rightStack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

                title.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 11),
                title.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -12),
                title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 9),

                subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                subtitle.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -12),
                subtitle.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -9)
            ])
            return cell
        }
    }

    @objc private func openSelected() {
        let clicked = table.clickedRow
        if clicked >= 0 {
            guard rows.indices.contains(clicked), case .entry = rows[clicked] else { return }
        }
        open(reveal: false)
    }

    private func open(reveal: Bool) {
        guard let item = selectedEntry() else { return }
        if item.kind == .command { onCommand?(item.id); return }
        let url = URL(fileURLWithPath: item.id)
        hide()
        if reveal {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func goBack() { showLauncher() }
    @objc private func openSettings() { onSettings?() }

    func handle(_ event: NSEvent) -> NSEvent? {
        guard panel.isKeyWindow, isRecordingShortcut?() != true else { return event }
        guard (panel.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            if key == "w" { hide(); return nil }
            // 非激活面板没有可用的应用菜单，与旧版一样直接转发编辑命令。
            let actions: [String: Selector] = [
                "x": #selector(NSText.cut(_:)),
                "c": #selector(NSText.copy(_:)),
                "v": #selector(NSText.paste(_:)),
                "a": #selector(NSText.selectAll(_:))
            ]
            if let action = actions[key], NSApp.sendAction(action, to: nil, from: nil) { return nil }
            if key == "s", let hosts = content as? HostsViewController { hosts.save(); return nil }
            if key == "f", content != nil, !(content is PluginHostController) {
                let sender = NSMenuItem()
                sender.tag = 1
                if NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)), to: nil, from: sender) { return nil }
            }
        }
        if event.keyCode == 53 {
            if content != nil { goBack() } else { hide() }
            return nil
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "," {
            openSettings()
            return nil
        }
        if let text = Self.binding(event), let expected = fullscreenShortcut,
           (try? ShortcutBinding(text)) == (try? ShortcutBinding(expected)) {
            toggleFullscreen()
            return nil
        }
        guard content == nil else { return event }
        if event.keyCode == 125 || event.keyCode == 126 {
            guard let next = nextSelectableRow(from: table.selectedRow, delta: event.keyCode == 125 ? 1 : -1) else { return nil }
            table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            if next == firstSelectableRow() {
                table.scrollRowToVisible(0)
            } else {
                table.scrollRowToVisible(next)
            }
            return nil
        }
        if event.keyCode == 36 {
            open(reveal: event.modifierFlags.contains(.command))
            return nil
        }
        if event.keyCode == 48, let entry = selectedEntry(), entry.kind == .directory {
            search.stringValue = entry.id + "/"
            query()
            return nil
        }
        return event
    }

    private static func binding(_ event: NSEvent) -> String? { ShortcutManager.eventText(event) }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let accentObserver { NotificationCenter.default.removeObserver(accentObserver) }
    }
}
