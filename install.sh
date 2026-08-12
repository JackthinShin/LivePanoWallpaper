#!/bin/bash
# LivePanoWallpaper 一键安装（屏保方案）
# 用法: ./install.sh
# 作用: 编译安装屏保 + 菜单栏控制工具，启用「屏保作为壁纸」，写入默认参数并启动。
# 卸载: ./uninstall.sh
set -euo pipefail
cd "$(dirname "$0")"

# ---------- 环境检查 ----------
if ! command -v swiftc >/dev/null 2>&1; then
    echo "错误: 需要 Xcode 命令行工具（提供 swiftc 编译器）。"
    echo "安装: 运行  xcode-select --install  后重新执行本脚本。"
    exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "错误: 需要 python3。"
    exit 1
fi

VER=$(sw_vers -productVersion 2>/dev/null || echo "0.0")
MAJOR=${VER%%.*}

echo "=========================================================="
echo "  LivePanoWallpaper 一键安装"
echo "  macOS $VER  ·  Xcode CLT OK"
echo "=========================================================="

echo ""
echo "[1/4] 编译并安装屏保（PanoScreenSaver.saver）"
screensaver/build_screensaver.sh --install

echo ""
echo "[2/4] 编译并安装菜单栏控制工具（PanoControl）"
menubar/build.sh --install

echo ""
echo "[3/4] 启用「屏保作为壁纸」"
SAVER="$HOME/Library/Screen Savers/PanoScreenSaver.saver"
python3 scripts/wallpaper.py enable "$SAVER"
echo "重启壁纸进程以生效……"
killall WallpaperAgent legacyScreenSaver 2>/dev/null || true
sleep 3

echo ""
echo "[4/4] 写入默认参数并启动菜单栏工具"
killall PanoControl 2>/dev/null || true
open "$HOME/Applications/PanoControl.app"

echo ""
echo "=========================================================="
echo "  安装完成！"
echo ""
echo "  · 壁纸已切换为 360° 全景旋转壁纸（默认 6°/s 顺时针）"
echo "  · 调整速度/方向/视角/视野：点菜单栏「全景壁纸」图标"
echo "  · 更换全景图：把等距图另存为 screensaver/Assets/pano.jpg，"
echo "    重新运行 ./install.sh"
echo "  · 卸载：运行 ./uninstall.sh"
echo "=========================================================="

if [ "$MAJOR" -lt 26 ] 2>/dev/null; then
    echo ""
    echo "提示: 你用的 macOS $VER。若上方壁纸切换不生效，"
    echo "      可在「系统设置 → 屏幕保护程序」里手动点「用作墙纸」试试。"
fi
