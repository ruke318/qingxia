# Swift 原生重写进度

方案与执行计划：docs/superpowers/specs/2026-11-17-swift-native-design.md、docs/superpowers/plans/2026-11-17-swift-native.md。

- 用户已选择保留旧网页插件兼容、按需加载关闭释放；原生主体重写已授权。
- 独立工作树 codex/swift-native 已建立，原版及其未提交修复完整保留。
- 合同预检：任务1生产Database/ClipboardService/HostsService供任务2、4消费；任务2生产PluginCatalog/PluginHostController供任务4；任务3仅依赖Database和onNotice，独立捕获UI；任务4消费以上接口。各任务文件不交叉。
- 资源目标以“未打开插件不创建WKWebView、截图/插件关闭释放对象”为可验证条件，不承诺未经测量的固定内存数字。
- 任务1：待开始。
- 任务2：待开始。
- 任务3：待开始。
- 任务4：待开始。
- 任务5：待开始。
