#!/bin/bash
# LivePanoWallpaper 一键卸载
# 用法: ./uninstall.sh
# 作用: 停止菜单栏工具、删除屏保与 App、还原壁纸配置为安装前的状态。
set -euo pipefail
cd "$(dirname "$0")"

echo "==> 停止菜单栏控制工具（PanoControl）"
killall PanoControl 2>/dev/null || true

echo "==> 删除屏保（~/Library/Screen Savers/PanoScreenSaver.saver）"
rm -rf "$HOME/Library/Screen Savers/PanoScreenSaver.saver"

echo "==> 删除菜单栏控制工具（~/Applications/PanoControl.app）"
rm -rf "$HOME/Applications/PanoControl.app"

echo "==> 还原壁纸配置"
if [ -f "scripts/wallpaper.py" ]; then
    python3 scripts/wallpaper.py disable
else
    # 仓库已删脚本时兜底
    echo "  未找到 scripts/wallpaper.py，跳过（可手动删除 $HOME/Library/Application Support/com.apple.wallpaper/Store/Index.plist.pre-livepano）"
fi

echo "==> 重启壁纸进程"
killall WallpaperAgent legacyScreenSaver 2>/dev/null || true

echo "==> 清理参数配置文件"
rm -f "$HOME/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/tmp/pano_config.plist" 2>/dev/null || true

echo ""
echo "卸载完成。桌面壁纸已还原为之前的状态。"
