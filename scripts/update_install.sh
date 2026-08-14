#!/bin/bash
# 预编译更新安装（由 PanoControl「检查更新」触发，在解压的更新包目录内运行）
# 作用：替换 屏保 + PanoControl，合并壁纸包，随后重启组件。
# 说明：所有路径都在用户目录内，无需 sudo。
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
LIB="$HOME/Library/Screen Savers"
APPS="$HOME/Applications"
GALLERY="$HOME/Pictures/PanoWallpaper"

echo "[更新] 替换屏保（PanoScreenSaver.saver）…"
rm -rf "$LIB/PanoScreenSaver.saver"
cp -R "$SRC/PanoScreenSaver.saver" "$LIB/"

echo "[更新] 替换菜单栏工具（PanoControl.app）…"
killall PanoControl 2>/dev/null || true
rm -rf "$APPS/PanoControl.app"
cp -R "$SRC/PanoControl.app" "$APPS/"

echo "[更新] 合并壁纸包到图库…"
mkdir -p "$GALLERY"
if ls "$SRC/wallpapers/"*.jpg >/dev/null 2>&1; then
    cp "$SRC/wallpapers/"*.jpg "$GALLERY/" 2>/dev/null || true
fi

echo "[更新] 重启组件…"
open "$APPS/PanoControl.app"
killall legacyScreenSaver WallpaperAgent 2>/dev/null || true

echo "[更新] 完成"
