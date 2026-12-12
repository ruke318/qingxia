import AppKit
import Foundation
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct ThemeAndDesignSystemTests {
    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }

    @Test("AccentPalette 对系统蓝、系统黄、石墨灰的 WCAG 亮度与对比度派生准确")
    func accentPaletteDerivation() {
        let lightSurface = NSColor(srgbRed: 242 / 255, green: 244 / 255, blue: 247 / 255, alpha: 1)
        let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

        // 1. 系统蓝 #007AFF
        let blue = Theme.AccentPalette(baseColor: NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1))
        #expect(blue.accentHex == "#007aff")
        #expect(blue.relativeLuminance > 0.20 && blue.relativeLuminance < 0.45)
        #expect(blue.onAccentHex == "#ffffff")
        #expect(Theme.AccentPalette.contrastRatio(blue.accentText, lightSurface) >= 4.5)
        #expect(Theme.AccentPalette.contrastRatio(blue.accentText, white) >= 4.5)
        #expect(Theme.AccentPalette.luminance(of: blue.accentHover) < blue.relativeLuminance)

        // 2. 系统黄 #FFD60A（高亮度 L > 0.45，onAccent 必须切深墨 #1c2128，accentText 压暗保 >= 4.5:1）
        let yellow = Theme.AccentPalette(baseColor: NSColor(srgbRed: 1, green: 214 / 255, blue: 10 / 255, alpha: 1))
        #expect(yellow.relativeLuminance > 0.45)
        #expect(yellow.onAccentHex == "#1c2128")
        #expect(Theme.AccentPalette.contrastRatio(yellow.accent, yellow.onAccent) >= 7.0)
        #expect(Theme.AccentPalette.contrastRatio(yellow.accentText, lightSurface) >= 4.5)
        #expect(Theme.AccentPalette.contrastRatio(yellow.accentText, white) >= 4.5)
        #expect(Theme.AccentPalette.luminance(of: yellow.accentHover) < yellow.relativeLuminance)

        // 3. 石墨灰 #8E8E93（低饱和度，L > 0.20，accentText 压暗保 >= 4.5:1，onAccent 白色）
        let graphite = Theme.AccentPalette(baseColor: NSColor(srgbRed: 142 / 255, green: 142 / 255, blue: 147 / 255, alpha: 1))
        #expect(graphite.relativeLuminance > 0.20 && graphite.relativeLuminance < 0.45)
        #expect(graphite.onAccentHex == "#ffffff")
        #expect(Theme.AccentPalette.contrastRatio(graphite.accentText, lightSurface) >= 4.5)
        #expect(Theme.AccentPalette.contrastRatio(graphite.accentText, white) >= 4.5)
        #expect(Theme.AccentPalette.luminance(of: graphite.accentHover) < graphite.relativeLuminance)

        // 4. 透明度派生 Token 精确对齐规范
        #expect(abs(blue.accentSoft.alphaComponent - 0.12) < 0.001)
        #expect(abs(blue.accentSoftHover.alphaComponent - 0.18) < 0.001)
        #expect(abs(blue.selected.alphaComponent - 0.14) < 0.001)
        #expect(abs(blue.accentBorder.alphaComponent - 0.30) < 0.001)
        #expect(abs(blue.selection.alphaComponent - 0.22) < 0.001)
        #expect(abs(blue.focus.alphaComponent - 0.45) < 0.001)
    }

    @Test("动态 themeCSS 包含 L1/L2 材质变量、派生强调色、滚动条与 select 美化")
    func dynamicThemeCSSGeneration() {
        let palette = Theme.AccentPalette(baseColor: NSColor(srgbRed: 1, green: 214 / 255, blue: 10 / 255, alpha: 1))
        let css = PluginHostController.themeCSS(for: palette)
        #expect(css.contains("--qb-surface: rgba(28, 36, 48, .035);"))
        #expect(css.contains("--qb-surface-raised: rgba(255, 255, 255, .62);"))
        #expect(css.contains("--qb-surface-raised-hover: rgba(255, 255, 255, .82);"))
        #expect(css.contains("--qb-surface-raised-focus: rgba(255, 255, 255, .92);"))
        #expect(css.contains("--qb-accent: \(palette.accentHex);"))
        #expect(css.contains("--qb-accent-hover: \(palette.accentHoverHex);"))
        #expect(css.contains("--qb-accent-text: \(palette.accentTextHex);"))
        #expect(css.contains("--qb-on-accent: #1c2128;"))
        #expect(css.contains(":where(*::-webkit-scrollbar)"))
        #expect(css.contains(":where(select)"))
        #expect(!css.contains("#3f7f63"))
    }

    @Test("ToolButton 修复 systemRed 危险态且 DesignSystem 基础组件可用")
    func designSystemControls() {
        _ = NSApplication.shared
        let remove = ToolUI.button("删除", target: nil, action: #selector(NSObject.description))
        remove.contentTintColor = .systemRed
        #expect(remove.isDestructiveStyle == true)
        #expect(remove.resolvedForegroundColor() == Theme.danger)
        #expect((remove.font?.pointSize ?? 0) >= 12)

        let primary = QBButton(title: "确定", symbolName: "checkmark", style: .primary)
        #expect(primary.intrinsicContentSize.height == 30)
        #expect(primary.intrinsicContentSize.width > 50)

        let keycap = QBKeycap("⌘⌃F")
        #expect(keycap.intrinsicContentSize.height == 18)
        #expect(keycap.intrinsicContentSize.width >= 18)

        let segmented = QBSegmented(segments: ["全部", "文本", "图片", "文件"])
        #expect(segmented.selectedIndex == 0)
        #expect(segmented.intrinsicContentSize.height == 30)

        let toggle = QBSwitch(frame: .zero)
        #expect(toggle.intrinsicContentSize == NSSize(width: 30, height: 18))

        let searchField = QBSearchField(frame: NSRect(x: 0, y: 0, width: 220, height: 30))
        searchField.stringValue = "hello"
        #expect(searchField.stringValue == "hello")

        let empty = QBEmptyStateView(symbolName: "tray", title: "暂无内容", subtitle: "复制内容后将自动出现在这里", actionTitle: "刷新")
        #expect(descendants(empty).compactMap { $0 as? QBButton }.count == 1)
    }

    @Test("Launcher 结果分组、搜索词高亮、键帽底栏与独立提示胶囊")
    func launcherResultsFooterAndPreview() throws {
        _ = NSApplication.shared
        let launcher = LauncherController()
        launcher.panel.alphaValue = 0
        defer { launcher.hide(); launcher.panel.close() }

        let entries: [SearchEntry] = [
            SearchEntry(id: "json-tools:open", title: "格式化编辑器", subtitle: "格式化 JSON / XML / HTML", kind: .command),
            SearchEntry(id: "clipboard-history:open", title: "剪贴板", subtitle: "搜索历史文本、图片与文件", kind: .command),
            SearchEntry(id: "/Applications/Safari.app", title: "Safari 浏览器", subtitle: "/Applications", kind: .application),
            SearchEntry(id: "/Users/demo/Documents", title: "Documents", subtitle: "/Users/demo", kind: .directory)
        ]
        launcher.commandIcons = [
            "json-tools:open": PluginIcon.builtin("json-tools") ?? PluginIcon.fallback,
            "clipboard-history:open": PluginIcon.builtin("clipboard-history") ?? PluginIcon.fallback
        ]
        launcher.commandShortcuts = ["json-tools:open": "⌥ ⇧ J", "clipboard-history:open": "⌥ ⇧ V"]
        launcher.showLauncher()
        launcher.applySearchResults(entries, query: "格式")

        // 分组结构：插件与命令(2) + 应用程序(1) + 目录(1) = 3 个分组头 + 4 个条目
        #expect(launcher.rows.count == 7)
        #expect(launcher.rows[0] == .section("插件与命令"))
        #expect(launcher.rows[1] == .entry(entries[0]))
        #expect(launcher.rows[3] == .section("应用程序"))
        #expect(launcher.rows[5] == .section("目录"))

        // 搜索词高亮：命中区间使用 accentText 与 semibold
        let palette = Theme.accentPalette
        let highlighted = LauncherController.highlightedTitle("格式化编辑器", query: "格式", palette: palette)
        let matchedColor = highlighted.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let normalColor = highlighted.attribute(.foregroundColor, at: 3, effectiveRange: nil) as? NSColor
        #expect(matchedColor == palette.accentText)
        #expect(normalColor == Theme.ink)

        // 底栏键帽：32pt 轻透底栏，左侧 ↑↓ / ↵ / Tab，右侧 Esc
        let root = try #require(launcher.panel.contentView)
        let footer = try #require(descendants(root).compactMap { $0 as? LauncherFooterBar }.first)
        #expect(!footer.isHidden)
        #expect(LauncherController.footerHeight == 32)
        let caps = descendants(footer).compactMap { $0 as? QBKeycap }.map(\.text)
        #expect(caps.contains("↑↓"))
        #expect(caps.contains("↵"))
        #expect(caps.contains("Tab"))
        #expect(caps.contains("Esc"))

        // 列表行对齐浅色毛玻璃草稿：淡强调色底(0.11) + 3pt 圆头左竖条 + 28×28 彩色柔底图标 + 右侧柔和无边框浅灰快捷键胶囊
        let table = try #require(descendants(root).compactMap { $0 as? NSTableView }.first)
        if let selectedRowView = launcher.tableView(table, rowViewForRow: 1) as? QBHoverRowView {
            #expect(selectedRowView.showsAccentIndicator == true)
            #expect(selectedRowView.rowCornerRadius == 9)
        }
        #expect(abs(Theme.rowSelected.alphaComponent - 0.11) < 0.001)
        let firstCell = try #require(launcher.tableView(table, viewFor: table.tableColumns.first, row: 1))
        let pills = descendants(firstCell).compactMap { $0 as? QBShortcutPill }.filter { !$0.isHidden }
        #expect(pills.map(\.text) == ["⌥⇧J"])
        let cellLabels = descendants(firstCell).compactMap { ($0 as? NSTextField)?.stringValue }
        #expect(!cellLabels.contains("插件"))

        // 渲染离屏视觉自检图到 /tmp/agent-work/json-font-fix/
        let previewDir = URL(fileURLWithPath: "/tmp/agent-work/json-font-fix")
        try FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)

        // 1) 主启动器列表图（含截图/剪贴板/Hosts/格式化编辑器全套彩色柔底图标、淡蓝选中态+3pt左竖条、右侧柔和浅灰胶囊、垂直居中搜索字）
        let showcaseEntries: [SearchEntry] = [
            SearchEntry(id: "screenshot", title: "截图与标注", subtitle: "框选、标注、复制与贴图", kind: .command),
            SearchEntry(id: "clipboard-history:open", title: "剪贴板历史", subtitle: "搜索最近复制的文本、图片与文件", kind: .command),
            SearchEntry(id: "hosts-switch:open", title: "Hosts 切换", subtitle: "一键切换多环境 Hosts 分组", kind: .command),
            SearchEntry(id: "json-tools:open", title: "格式化编辑器", subtitle: "格式化 JSON / XML / HTML 与 JSONPath 查询", kind: .command),
            SearchEntry(id: "/Users/demo/Documents", title: "Documents", subtitle: "/Users/demo", kind: .directory)
        ]
        launcher.commandIcons = Dictionary(uniqueKeysWithValues: showcaseEntries.filter { $0.kind == .command }.map { ($0.id, PluginIcon.builtin($0.id) ?? PluginIcon.fallback) })
        launcher.commandShortcuts = [
            "screenshot": "⌥ ⇧ A",
            "clipboard-history:open": "⌥ ⇧ V",
            "hosts-switch:open": "⌥ ⇧ H",
            "json-tools:open": "⌥ ⇧ J"
        ]
        let searchField = try #require(descendants(root).compactMap { $0 as? LauncherTextField }.first)
        searchField.stringValue = "截图"
        launcher.applySearchResults(showcaseEntries, query: "截图")
        root.layoutSubtreeIfNeeded()
        do {
            let canvasSize = NSSize(width: root.bounds.width + 64, height: root.bounds.height + 64)
            let snapshot = NSView(frame: NSRect(origin: .zero, size: canvasSize))
            snapshot.wantsLayer = true
            snapshot.layer?.backgroundColor = NSColor(srgbRed: 0.89, green: 0.92, blue: 0.96, alpha: 1).cgColor
            if let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
                root.cacheDisplay(in: root.bounds, to: rep)
                let img = NSImage(size: root.bounds.size)
                img.addRepresentation(rep)
                let card = NSImageView(frame: NSRect(x: 32, y: 32, width: root.bounds.width, height: root.bounds.height))
                card.image = img
                card.wantsLayer = true
                card.layer?.cornerRadius = Theme.Radius.window
                card.shadow = NSShadow()
                card.shadow?.shadowColor = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.16)
                card.shadow?.shadowBlurRadius = 22
                card.shadow?.shadowOffset = NSSize(width: 0, height: -8)
                snapshot.addSubview(card)
                if let fullRep = snapshot.bitmapImageRepForCachingDisplay(in: snapshot.bounds) {
                    snapshot.cacheDisplay(in: snapshot.bounds, to: fullRep)
                    if let finalPng = fullRep.representation(using: .png, properties: [:]) {
                        try finalPng.write(to: previewDir.appendingPathComponent("launcher-mockup-aligned.png"))
                    }
                }
            }
        }

        // 2) 格式化编辑器 + 48pt 插件头视觉自检图（验证等宽字体、行距、行号对齐、底部查询栏/状态栏/按钮栏）
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let previewDB = try Database(url: tempRoot.appendingPathComponent("preview.sqlite3"))
        try previewDB.setPluginValue(
            "{\n  \"event_code\": \"SCALE_HIGH_RISK_NOTIFY\",\n  \"event_name\": \"高风险量表告警通知\",\n  \"description\": \"量表命中高风险告警后触发下游通知\",\n  \"downstream_provider\": \"care_plan_service\",\n  \"trigger_mode\": \"DOWNSTREAM_RPC\",\n  \"enabled\": true\n}",
            pluginID: "json-tools",
            key: "draft"
        )
        launcher.commands = showcaseEntries
        let formatterController = FormatterViewController(database: previewDB)
        launcher.show(formatterController, pluginCommandID: "json-tools:open")
        root.layoutSubtreeIfNeeded()
        if let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
            root.cacheDisplay(in: root.bounds, to: rep)
            let canvasSize = NSSize(width: root.bounds.width + 64, height: root.bounds.height + 64)
            let snapshot = NSView(frame: NSRect(origin: .zero, size: canvasSize))
            snapshot.wantsLayer = true
            snapshot.layer?.backgroundColor = NSColor(srgbRed: 0.89, green: 0.92, blue: 0.96, alpha: 1).cgColor
            let img = NSImage(size: root.bounds.size)
            img.addRepresentation(rep)
            let card = NSImageView(frame: NSRect(x: 32, y: 32, width: root.bounds.width, height: root.bounds.height))
            card.image = img
            card.wantsLayer = true
            card.layer?.cornerRadius = Theme.Radius.window
            card.shadow = NSShadow()
            card.shadow?.shadowColor = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.16)
            card.shadow?.shadowBlurRadius = 22
            card.shadow?.shadowOffset = NSSize(width: 0, height: -8)
            snapshot.addSubview(card)
            if let fullRep = snapshot.bitmapImageRepForCachingDisplay(in: snapshot.bounds) {
                snapshot.cacheDisplay(in: snapshot.bounds, to: fullRep)
                if let png = fullRep.representation(using: .png, properties: [:]) {
                    try png.write(to: previewDir.appendingPathComponent("formatter-editor-check.png"))
                }
            }
        }

        // 错误提示胶囊独立展示
        launcher.showLauncher()
        launcher.showNotice("插件已停用或不存在，请在设置中检查")
        let capsule = try #require(descendants(root).compactMap { $0 as? LauncherNoticeCapsule }.first)
        #expect(!capsule.isHidden)
        #expect(capsule.message == "插件已停用或不存在，请在设置中检查")
    }

    @Test("菜单栏 18×18 矢量模板图标、录屏状态切换与快捷键映射")
    func statusBarTemplateIconAndShortcuts() {
        _ = NSApplication.shared
        let standard = StatusBarIcon.standard()
        #expect(standard.size == NSSize(width: 18, height: 18))
        #expect(standard.isTemplate == true)

        let recording = StatusBarIcon.recording()
        #expect(recording.size == NSSize(width: 18, height: 18))
        #expect(recording.isTemplate == false)

        let item = NSMenuItem(title: "截图", action: nil, keyEquivalent: "")
        StatusBarIcon.applyShortcut("Alt+Shift+A", to: item)
        #expect(item.keyEquivalent == "a")
        #expect(item.keyEquivalentModifierMask == [.option, .shift])

        let launcherItem = NSMenuItem(title: "打开轻匣", action: nil, keyEquivalent: "")
        StatusBarIcon.applyShortcut("Alt+Space", to: launcherItem)
        #expect(launcherItem.keyEquivalent == " ")
        #expect(launcherItem.keyEquivalentModifierMask == [.option])
    }
}
