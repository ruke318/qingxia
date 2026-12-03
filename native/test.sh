#!/bin/bash
set -euo pipefail
qingbox_script_dir="$(cd "$(dirname "$0")" && pwd)"
qingbox_developer_root="$(xcode-select -p)"
qingbox_frameworks="$qingbox_developer_root/Library/Developer/Frameworks"
if [[ ! -d "$qingbox_frameworks/Testing.framework" ]]; then
    qingbox_frameworks="$qingbox_developer_root/Platforms/MacOSX.platform/Developer/Library/Frameworks"
fi
if [[ ! -d "$qingbox_frameworks/Testing.framework" ]]; then
    echo "当前 Swift 工具链缺少 Testing.framework，请安装包含 Swift 6 的开发工具。" >&2
    exit 1
fi
# Command Line Tools 的 Foundation 测试覆盖模块未完整分发，禁用自动交叉导入即可使用系统测试框架。
# 原生窗体测试共用 NSApplication，串行执行以免测试窗口互相争抢键盘焦点。
exec swift test --package-path "$qingbox_script_dir" --disable-xctest --no-parallel \
    -Xswiftc -F -Xswiftc "$qingbox_frameworks" \
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
    -Xlinker -rpath -Xlinker "$qingbox_frameworks" "$@"
