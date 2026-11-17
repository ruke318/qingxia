# 原生模块集成约定

全部源码中文说明。Swift 工具链 6、语言模式 5，AppKit 类标记 @MainActor。模块 QingboxCore 为 public 类型，QingboxNative 为 executable 内部类型。工作树 /Users/chenrenhuan/.codex/worktrees/qingbox-swift/qingbox；沙箱写入需 exec_command require_escalated，正常读无需。原版参考 /Users/chenrenhuan/Documents/codexapp/qingbox（含最近未提交修复）。不允许修改原版。

## 数据与工具接口

QingboxCore 提供 public final class Database: @unchecked Sendable：init(url: URL? = nil) throws，nil 使用 QINGBOX_DATA_DIR 环境变量或 ~/Library/Application Support/local.qingbox.desktop/qingbox.sqlite3；value(_ key: String) throws -> String?、set(_ value: String?, for key: String) throws、pluginValue(pluginID: String,key:String) throws -> Any?、setPluginValue(_ value: Any,pluginID:String,key:String) throws。保留旧库schema，在线备份；测试传临时URL。

原生工具提供 @MainActor ClipboardService.init(database:Database)、start()、stop()、snapshot(kind:String,since:UInt64?) throws -> [String:Any]、copy(id:Int64) throws；ClipboardViewController.init(service:ClipboardService)。HostsService.init(database:Database)、snapshot() throws -> [String:Any]、save(groups:[[String:Any]],version:String) async throws -> [String:Any]；HostsViewController.init(service:HostsService)。关闭面板应释放视图但 ClipboardService 继续监测。

## 插件接口

PluginCatalog.init(database:Database)、reload() throws、plugins:[NativePlugin]、commands:[PluginCommand]、setEnabled(_ plugin:NativePlugin,enabled:Bool) throws、importPlugin(from:URL) throws、removePlugin(_ plugin:NativePlugin) throws。
NativePlugin 至少具有 id/name/version/builtin/enabled/directory/commands/permissions。PluginCommand 至少 id（完整plugin:command）、title、keywords、pluginID、commandID。
PluginHostController.init(plugin:NativePlugin,command:PluginCommand,database:Database,clipboard:ClipboardService,hosts:HostsService)；onBack:(()->Void)?、onHide:(()->Void)?、shortcutGet:((String)->String?)?、shortcutSet:((String,String?)throws->Void)?、close()。onHide/back 和切换视图均必须释放 WKWebView、script handler、令牌及 URL handler。保留原 SDK 握手 protocol:1、MessagePort 请求与响应格式。

## 捕获接口

@MainActor final class CaptureCoordinator: init(database:Database)、startScreenshot()、startRecording()、stopRecording()、cancel()、isRecording:Bool、onNotice:((String)->Void)?。截图采用原生CGImage绘制。截图能含轻匣自身，录屏排除全部自身界面；声音默认关闭，点击圆圈。CaptureCoordinator 结束释放画面和窗口，无 WKWebView。不要写 main/launcher/settings 文件。

## 主入口与设置

由集成负责人实现 AppMain.swift、ApplicationDelegate.swift、LauncherController.swift、SearchService.swift、ShortcutManager.swift、SettingsController.swift、FormatterViewController.swift、Theme.swift、Resources/ 与打包脚本。其他任务不能修改这些文件或 Package.swift。

Database 的快捷键键名以原版 shortcuts.rs 为准。插件字段完整结构与系统 bridge 以原代码/SDK为准，不能按本文简化后遗漏。
