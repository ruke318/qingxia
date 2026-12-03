from pathlib import Path
import sqlite3, shutil
source=Path.home()/"Library/Application Support/local.qingbox.desktop"
target=Path.home()/"Library/Application Support/local.qingbox.desktop.swift-preview"
if target.exists():
    raise SystemExit("原生预览数据已存在，保留现有数据，不重复覆盖")
target.mkdir(parents=True)
original=source/"qingbox.sqlite3"
if original.exists():
    with sqlite3.connect(f"file:{original}?mode=ro",uri=True) as current,sqlite3.connect(target/"qingbox.sqlite3") as copied:
        current.backup(copied)
if (source/"plugins").exists():shutil.copytree(source/"plugins",target/"plugins",symlinks=True)
print(f"已创建隔离的原生预览数据：{target}")
