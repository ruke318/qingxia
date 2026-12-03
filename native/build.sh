#!/bin/bash
set -euo pipefail
qingbox_native_root="$(cd "$(dirname "$0")" && pwd)"
qingbox_repo_root="$(dirname "$qingbox_native_root")"
qingbox_mode="${1:-release}"
qingbox_identifier="local.qingbox.desktop"
qingbox_name="轻匣"
if [[ "$qingbox_mode" == "--preview" ]]; then
    qingbox_identifier="local.qingbox.desktop.swift-preview"
    qingbox_name="轻匣原生预览"
elif [[ "$qingbox_mode" != "release" ]]; then
    echo "用法：native/build.sh [--preview]" >&2
    exit 1
fi
swift build --package-path "$qingbox_native_root" -c release --product QingboxNative
qingbox_bin_dir="$(swift build --package-path "$qingbox_native_root" -c release --show-bin-path)"
qingbox_app="$qingbox_native_root/Build/$qingbox_name.app"
mkdir -p "$qingbox_app/Contents/MacOS" "$qingbox_app/Contents/Resources"
cp "$qingbox_bin_dir/QingboxNative" "$qingbox_app/Contents/MacOS/QingboxNative"
cp "$qingbox_repo_root/src-tauri/icons/icon.icns" "$qingbox_app/Contents/Resources/icon.icns"
# 图标随应用发布；原生内置工具沿用旧版插件的原始 SVG。
cp -R "$qingbox_native_root/Sources/QingboxNative/Resources/PluginIcons" "$qingbox_app/Contents/Resources/"
cp -R "$qingbox_native_root/Sources/QingboxNative/Resources/SettingsIcons" "$qingbox_app/Contents/Resources/"
for qingbox_plugin_id in json-tools hosts-switch clipboard-history; do
    cp "$qingbox_repo_root/plugins/$qingbox_plugin_id/public/icon.svg" "$qingbox_app/Contents/Resources/PluginIcons/$qingbox_plugin_id.svg"
done
python3 - "$qingbox_app/Contents/Info.plist" "$qingbox_identifier" "$qingbox_name" "$qingbox_mode" <<'PLIST'
import plistlib,sys
path,identifier,name,mode=sys.argv[1:]
info={"CFBundleIdentifier":identifier,"CFBundleName":name,"CFBundleDisplayName":name,
"CFBundleExecutable":"QingboxNative","CFBundlePackageType":"APPL","CFBundleShortVersionString":"1.0.0",
"CFBundleVersion":"1","CFBundleIconFile":"icon.icns","LSUIElement":True,"LSMinimumSystemVersion":"15.0",
"NSHighResolutionCapable":True,"NSPrincipalClass":"NSApplication",
"NSMicrophoneUsageDescription":"仅在你为录屏开启麦克风时录制声音。",
"NSScreenCaptureUsageDescription":"用于你主动发起的截图和录屏。",
"NSDesktopFolderUsageDescription":"搜索桌面文件，并保存你录制的视频。",
"NSDocumentsFolderUsageDescription":"搜索文稿中的文件与目录。",
"NSDownloadsFolderUsageDescription":"搜索下载中的文件与目录。"}
if mode=="--preview":info.update(QingboxPreviewData=True,QingboxDisableHotkeys=True)
with open(path,"wb") as f:plistlib.dump(info,f)
PLIST
# 固定证书身份，禁止临时签名使现有屏幕权限失效。
codesign --force --sign "${QINGBOX_SIGNING_IDENTITY:-Qingbox Local Development}" --options runtime --timestamp=none "$qingbox_app"
codesign --verify --deep --strict --verbose=2 "$qingbox_app"
printf '原生应用包：%s\n' "$qingbox_app"
