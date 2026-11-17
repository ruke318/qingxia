# 轻匣 Swift 原生重写实施计划

执行方式：依照 subagent-driven-development 顺序派发模块实现与审查，主代理负责合同、集成、构建及实机验证；不在任务间请求重复批准。

目标：以 Swift + AppKit 替换 Tauri 常驻运行时，保留当前功能、数据及按需网页插件兼容。
架构：QingboxCore 负责可测试的数据/解析，QingboxNative 负责 AppKit 与系统服务，外部依赖仅系统框架及 SQLite3。
方案：../specs/2026-11-17-swift-native-design.md

## 全局约束

简体中文、macOS 15、原始数据库向后兼容、固定证书、测试数据隔离、网页插件只在使用时创建；不得重置用户权限或在开发期间写系统 hosts。所有新增源码放 native/。原版只作为只读参考。

## 任务与接口

1. 数据与原生工具：实现 Database、ClipboardService/ClipboardViewController、HostsService/HostsViewController，先写迁移、去重限额、PNG 原字节、Hosts 校验测试，再接界面。
2. 插件兼容：PluginCatalog、PluginHostController 与权限网关，读取旧 manifest，保留 SDK MessagePort v1。先测路径、权限、存储和释放，再验证旧编码/二维码/时间戳插件。只创建一个活动 WKWebView。
3. 捕获：CaptureCoordinator（startScreenshot、startRecording、stopRecording、cancel、isRecording），原生 ScreenshotCanvasView、标注/撤销/导出、贴图、滚动拼接、录制声音及点击圆圈。先写几何/状态/释放测试，使用原生 ScreenCaptureKit。
4. 主程序：AppMain/ApplicationDelegate、LauncherController、SearchService、ShortcutManager、SettingsController、原生格式化编辑器。读取 Database 已保存快捷键，正常关闭插件即释放；启动不触发屏幕权限。
5. 集成验收：swift test、release 构建、隔离数据实际启动、内存多轮检查、独立完整审查、同证书打包，完成迁移与回退说明后替换原版并核对真实使用。

核心接口约定见 native/INTEGRATION.md。每一项需在进度文档记录测试命令、结果和遗留问题；不得把未实现项标为完成。
