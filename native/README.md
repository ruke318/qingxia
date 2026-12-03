# 轻匣 Swift 原生版

Swift + AppKit，最低 macOS 15。主程序、设置、截图、录屏、剪贴板、Hosts 与格式化界面采用原生视图；本地网页插件只在打开时创建一个非持久 WKWebView，关闭即撤销令牌、解绑并释放。原版 Tauri 源码保留在仓库其他目录。

## 构建与验证

运行 `native/test.sh` 执行 Swift Testing。脚本兼容仅装 Command Line Tools 的环境，无需安装额外依赖。执行 `native/build.sh` 生成 `native/Build/轻匣.app`。默认使用现有 `Qingbox Local Development` 证书，不能改用临时签名。需要其他固定证书时可设置 `QINGBOX_SIGNING_IDENTITY`。

## 隔离预览

先运行 `python3 native/prepare-preview.py` 在线复制旧数据库及本地插件到独立预览目录；脚本拒绝覆盖已有预览数据。再运行 `native/build.sh --preview`，打开生成的“轻匣原生预览”。预览不注册全局快捷键，不写旧版数据库。预览身份的系统权限与正式应用独立，需要时由用户决定是否授权。

## 数据与回退

正式版继续读取 `~/Library/Application Support/local.qingbox.desktop/qingbox.sqlite3` 与同级 `plugins`，沿用现有表结构和键名。首次原生迁移之前生成 `.before-swift.bak` 在线备份，成功校验后才原子保存。不删除原表，仍能退回旧版。

正式替换前保留 `/Applications/轻匣.app` 的完整备份。没有完成真实窗口、捕获和插件验证的构建不能覆盖日常使用版。

## 当前实现状态

进度与真实验证证据见 `PROGRESS.md`；未完成的项目不视为功能已交付。
