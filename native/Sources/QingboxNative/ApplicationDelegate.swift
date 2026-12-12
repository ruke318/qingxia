import AppKit
import QingboxCore

@MainActor enum StatusBarIcon {
    /// 18×18 极简几何“匣/工具箱”矢量模板图标（深浅菜单栏自动反色）。
    static func standard() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // 主匣体圆角矩形轮廓
            let body = NSBezierPath(roundedRect: NSRect(x: 2.25, y: 2.5, width: 13.5, height: 10.5), xRadius: 2.6, yRadius: 2.6)
            body.lineWidth = 1.45
            body.stroke()

            // 顶部提手轮廓
            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 6.5, y: 13.0))
            handle.line(to: NSPoint(x: 6.5, y: 14.4))
            handle.curve(to: NSPoint(x: 7.7, y: 15.5), controlPoint1: NSPoint(x: 6.5, y: 15.1), controlPoint2: NSPoint(x: 7.0, y: 15.5))
            handle.line(to: NSPoint(x: 10.3, y: 15.5))
            handle.curve(to: NSPoint(x: 11.5, y: 14.4), controlPoint1: NSPoint(x: 11.0, y: 15.5), controlPoint2: NSPoint(x: 11.5, y: 15.1))
            handle.line(to: NSPoint(x: 11.5, y: 13.0))
            handle.lineWidth = 1.35
            handle.lineCapStyle = .round
            handle.stroke()

            // 盒盖横线（在中心扣锁两侧留空）
            let leftSeam = NSBezierPath()
            leftSeam.move(to: NSPoint(x: 2.5, y: 8.8))
            leftSeam.line(to: NSPoint(x: 7.3, y: 8.8))
            leftSeam.lineWidth = 1.2
            leftSeam.stroke()

            let rightSeam = NSBezierPath()
            rightSeam.move(to: NSPoint(x: 10.7, y: 8.8))
            rightSeam.line(to: NSPoint(x: 15.5, y: 8.8))
            rightSeam.lineWidth = 1.2
            rightSeam.stroke()

            // 居中匣扣
            let clasp = NSBezierPath(roundedRect: NSRect(x: 7.5, y: 7.4, width: 3.0, height: 2.8), xRadius: 0.9, yRadius: 0.9)
            clasp.fill()

            return true
        }
        image.isTemplate = true
        return image
    }

    /// 录屏进行中的醒目红色状态图标。
    static func recording() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let red = NSColor(srgbRed: 229 / 255, green: 57 / 255, blue: 53 / 255, alpha: 1)
            red.withAlphaComponent(0.24).setFill()
            NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 14, height: 14)).fill()

            red.setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: 2.75, y: 2.75, width: 12.5, height: 12.5))
            ring.lineWidth = 1.4
            ring.stroke()

            red.setFill()
            NSBezierPath(ovalIn: NSRect(x: 6, y: 6, width: 6, height: 6)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    static func applyShortcut(_ text: String?, to item: NSMenuItem) {
        guard let text, let binding = try? ShortcutBinding(text) else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            return
        }
        var mask: NSEvent.ModifierFlags = []
        if binding.modifiers & ShortcutBinding.command != 0 { mask.insert(.command) }
        if binding.modifiers & ShortcutBinding.option != 0 { mask.insert(.option) }
        if binding.modifiers & ShortcutBinding.control != 0 { mask.insert(.control) }
        if binding.modifiers & ShortcutBinding.shift != 0 { mask.insert(.shift) }

        let keyName = binding.text.split(separator: "+").last.map(String.init) ?? ""
        let keyEquivalent: String
        switch keyName {
        case "Space": keyEquivalent = " "
        case "Enter": keyEquivalent = "\r"
        case "Tab": keyEquivalent = "\t"
        case "Escape": keyEquivalent = "\u{1b}"
        case "Backspace": keyEquivalent = "\u{8}"
        case "Comma": keyEquivalent = ","
        case "Period": keyEquivalent = "."
        case "Slash": keyEquivalent = "/"
        case "Semicolon": keyEquivalent = ";"
        case "Minus": keyEquivalent = "-"
        case "Equal": keyEquivalent = "="
        default:
            keyEquivalent = keyName.count == 1 ? keyName.lowercased() : ""
        }
        item.keyEquivalent = keyEquivalent
        item.keyEquivalentModifierMask = keyEquivalent.isEmpty ? [] : mask
    }
}

@MainActor final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private var database: Database!
    private var launcher: LauncherController!
    private var clipboard: ClipboardService!
    private var hosts: HostsService!
    private var shortcuts: ShortcutManager!
    private var catalog: PluginCatalog!
    private var capture: CaptureCoordinator!
    private var activePlugin: PluginHostController?
    private var statusItem: NSStatusItem?
    private var trayLauncherItem: NSMenuItem?
    private var trayScreenshotItem: NSMenuItem?
    private var trayRecordItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            if Bundle.main.object(forInfoDictionaryKey: "QingboxPreviewData") as? Bool == true {
                let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.qingbox.desktop.swift-preview")
                setenv("QINGBOX_DATA_DIR", root.path, 1)
            }
            database = try Database()
            clipboard = ClipboardService(database: database)
            hosts = HostsService(database: database)
            catalog = PluginCatalog(database: database)
            try catalog.reload()
            shortcuts = ShortcutManager(database: database)
            capture = CaptureCoordinator(database: database)
            launcher = LauncherController()
            try initializeDefaults()
            launcher.onCommand = { [weak self] id in self?.perform(id, fromSearch: true) }
            launcher.onSettings = { [weak self] in self?.showSettings() }
            launcher.onDiagnostic = { [weak self] message in self?.log(message) }
            launcher.onDismiss = { [weak self] in self?.releasePlugin(); self?.shortcuts.recording = false; self?.shortcuts.onRecorded = nil }
            launcher.isRecordingShortcut = { [weak self] in self?.shortcuts.recording == true }
            launcher.isFocusRecoveryBlocked = { [weak self] in self?.capture.isActive == true }
            capture.onNotice = { [weak self] message in self?.launcher.showNotice(message) }
            capture.onDiagnostic = { [weak self] message in self?.log(message) }
            capture.onRecordingStateChange = { [weak self] recording in self?.updateRecordingStatus(recording) }
            shortcuts.onTrigger = { [weak self] id in self?.perform(id, fromSearch: false) }
            shortcuts.onChange = { [weak self] id, value in
                guard let self else { return }
                if id == "fullscreen" { self.launcher.fullscreenShortcut = value }
                self.syncShortcutDisplays()
            }
            setupMenus()
            reloadCommands()
            launcher.showLauncher()
            log("原生主程序启动，网页插件实例数 0")
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    private func initializeDefaults() throws {
        for (marker, key, value) in [("screenshot:initialized", "screenshot_shortcut", "Alt+Shift+A"), ("recording:initialized", "recording_shortcut", "Alt+Shift+R")] {
            if try database.value(marker) == nil {
                if try database.value(key) == nil { try database.set(value, for: key) }
                try database.set("true", for: marker)
            }
        }
    }

    private func reloadCommands() {
        if catalog.plugins.first(where: { $0.id == "clipboard-history" })?.enabled == true { clipboard.start() } else { clipboard.stop() }
        launcher.commands = [
            SearchEntry(id: "screenshot", title: "截图", subtitle: "框选、标注、复制与贴图", kind: .command, keywords: ["截图", "screenshot", "capture"]),
            SearchEntry(id: "recording", title: "录屏", subtitle: "区域录制，可选系统声音与麦克风", kind: .command, keywords: ["录屏", "record", "video"])
        ] + catalog.commands.map { command in
            SearchEntry(id: command.id, title: command.title, subtitle: catalog.plugins.first { $0.id == command.pluginID }?.name ?? "插件", kind: .command, keywords: command.keywords)
        }
        launcher.commandIcons = Dictionary(uniqueKeysWithValues: launcher.commands.map { ($0.id, catalog.icon(for: $0.id)) })
        if Bundle.main.object(forInfoDictionaryKey: "QingboxDisableHotkeys") as? Bool != true {
            shortcuts.reload(commandIDs: catalog.commands.map(\.id))
        }
        launcher.fullscreenShortcut = shortcuts.values["fullscreen"] ?? "Super+Control+F"
        syncShortcutDisplays()
    }

    private func syncShortcutDisplays() {
        var displayMap: [String: String] = [:]
        for (id, raw) in shortcuts.values {
            if let display = try? ShortcutBinding(raw).display {
                displayMap[id] = display
            }
        }
        launcher.commandShortcuts = displayMap
        if let item = trayLauncherItem { StatusBarIcon.applyShortcut(shortcuts.savedValue("launcher"), to: item) }
        if let item = trayScreenshotItem { StatusBarIcon.applyShortcut(shortcuts.savedValue("screenshot"), to: item) }
        if let item = trayRecordItem { StatusBarIcon.applyShortcut(shortcuts.savedValue("recording"), to: item) }
    }

    private func updateRecordingStatus(_ recording: Bool) {
        statusItem?.button?.image = recording ? StatusBarIcon.recording() : StatusBarIcon.standard()
        statusItem?.button?.toolTip = recording ? "轻匣 · 正在录屏（点击停止）" : "轻匣"
        trayRecordItem?.title = recording ? "停止录屏" : "录屏"
    }

    private func perform(_ id: String, fromSearch: Bool) {
        switch id {
        case "launcher":
            if !capture.isRecording { capture.cancel() }
            launcher.reopen()
        case "screenshot":
            if fromSearch { launcher.hide() }
            capture.startScreenshot()
        case "recording":
            if capture.isRecording { capture.stopRecording() }
            else { launcher.hide(); capture.startRecording() }
        case "fullscreen":
            launcher.toggleFullscreen()
        default:
            guard let command = catalog.commands.first(where: { $0.id == id }),
                  let plugin = catalog.plugins.first(where: { $0.id == command.pluginID }),
                  plugin.enabled else {
                launcher.showNotice("插件已停用或不存在，请在设置中检查")
                return
            }
            if plugin.manifest == nil {
                let controller: NSViewController
                switch plugin.id {
                case "clipboard-history": controller = ClipboardViewController(service: clipboard)
                case "hosts-switch": controller = HostsViewController(service: hosts)
                case "json-tools": controller = FormatterViewController(database: database)
                default: return
                }
                launcher.show(controller, pluginCommandID: id)
            } else {
                let controller = PluginHostController(plugin: plugin, command: command, database: database, clipboard: clipboard, hosts: hosts)
                controller.onBack = { [weak self] in self?.launcher.showLauncher() }
                controller.onHide = { [weak self] in self?.launcher.hide() }
                controller.shortcutGet = { [weak self] id in self?.shortcuts.values[id] }
                controller.shortcutSet = { [weak self] id, value in guard let self else { return }; try self.shortcuts.save(id, value: value) }
                launcher.show(controller, pluginCommandID: id)
                activePlugin = controller
                log("打开网页插件：\(plugin.id)，活动实例数 1")
            }
        }
    }

    private func releasePlugin() {
        if activePlugin != nil {
            activePlugin?.close()
            activePlugin = nil
            log("关闭网页插件，活动实例数 0")
        }
    }

    private func showSettings(tab: Int = 0) {
        if !launcher.isVisible { launcher.showLauncher() }
        let builtin = [
            ShortcutSettingsRow(id: "launcher", title: "唤起轻匣", group: "轻匣"),
            ShortcutSettingsRow(id: "fullscreen", title: "插件全屏", group: "轻匣"),
            ShortcutSettingsRow(id: "screenshot", title: "截图", group: "轻匣", suggestion: "Alt+Shift+A"),
            ShortcutSettingsRow(id: "recording", title: "录屏", group: "轻匣", suggestion: "Alt+Shift+R")
        ]
        let pluginRows = catalog.plugins.flatMap { plugin in
            plugin.commands.map { ShortcutSettingsRow(id: $0.id, title: $0.title, group: plugin.name, suggestion: $0.suggestedShortcut, enabled: plugin.enabled && plugin.error == nil) }
        }
        let controller = SettingsController(
            manager: shortcuts,
            shortcuts: builtin + pluginRows,
            plugins: catalog.plugins.map { PluginSettingsRow(id: $0.id, name: $0.name, version: $0.version, builtin: $0.builtin, enabled: $0.enabled, error: $0.error) },
            pluginIcons: Dictionary(uniqueKeysWithValues: catalog.plugins.map { ($0.id, catalog.icon(for: $0.id)) }),
            selectedTab: tab
        )
        controller.onBack = { [weak self] in self?.launcher.showLauncher() }
        controller.onImport = { [weak self] url in try self?.catalog.importPlugin(from: url) }
        controller.onEnable = { [weak self] id, enabled in guard let self, let plugin = self.catalog.plugins.first(where: { $0.id == id }) else { return }; try self.catalog.setEnabled(plugin, enabled: enabled) }
        controller.onRemove = { [weak self] id in guard let self, let plugin = self.catalog.plugins.first(where: { $0.id == id }) else { return }; try self.catalog.removePlugin(plugin) }
        controller.onReload = { [weak self, weak controller] in let tab = controller?.selectedTab ?? 0; self?.reloadCommands(); self?.showSettings(tab: tab) }
        launcher.show(controller)
    }

    private func setupMenus() {
        let main = NSMenu(), application = NSMenu(), appItem = NSMenuItem()
        appItem.submenu = application
        main.addItem(appItem)
        let show = NSMenuItem(title: "打开轻匣", action: #selector(openLauncher), keyEquivalent: "")
        show.target = self
        application.addItem(show)
        let settings = NSMenuItem(title: "设置…", action: #selector(settingsAction), keyEquivalent: ",")
        settings.target = self
        application.addItem(settings)
        application.addItem(.separator())
        application.addItem(NSMenuItem(title: "退出轻匣", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let edit = NSMenu(title: "编辑"), editItem = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        main.addItem(editItem)
        for (title, action, key) in [("撤销", Selector(("undo:")), "z"), ("重做", Selector(("redo:")), "Z"), ("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"), ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
        }
        let find = NSMenuItem(title: "查找…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = 1
        edit.addItem(find)
        NSApp.mainMenu = main

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.title = ""
        status.button?.image = StatusBarIcon.standard()
        status.button?.imagePosition = .imageOnly
        status.button?.toolTip = "轻匣"

        let tray = NSMenu()
        let openItem = NSMenuItem(title: "打开轻匣", action: #selector(openLauncher), keyEquivalent: "")
        openItem.target = self
        trayLauncherItem = openItem
        tray.addItem(openItem)

        tray.addItem(.separator())

        let shotItem = NSMenuItem(title: "截图", action: #selector(screenshotAction), keyEquivalent: "")
        shotItem.target = self
        trayScreenshotItem = shotItem
        tray.addItem(shotItem)

        let recordItem = NSMenuItem(title: "录屏", action: #selector(recordAction), keyEquivalent: "")
        recordItem.target = self
        trayRecordItem = recordItem
        tray.addItem(recordItem)

        tray.addItem(.separator())

        let traySettings = NSMenuItem(title: "设置与插件…", action: #selector(settingsAction), keyEquivalent: ",")
        traySettings.keyEquivalentModifierMask = [.command]
        traySettings.target = self
        tray.addItem(traySettings)

        let quit = NSMenuItem(title: "退出轻匣", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = [.command]
        tray.addItem(quit)

        status.menu = tray
        statusItem = status
    }

    @objc private func openLauncher() { perform("launcher", fromSearch: false) }
    @objc private func screenshotAction() { perform("screenshot", fromSearch: true) }
    @objc private func recordAction() { perform("recording", fromSearch: true) }
    @objc private func settingsAction() { showSettings() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        launcher?.reopen()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if capture?.isRecording == true {
            capture.finishBeforeTermination { sender.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        launcher?.hide()
        capture?.cancel()
        releasePlugin()
        clipboard?.stop()
        shortcuts?.stop()
    }

    private func log(_ message: String) {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/轻匣")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("native.log")
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data("\(Date()) \(message)\n".utf8))
    }
}
