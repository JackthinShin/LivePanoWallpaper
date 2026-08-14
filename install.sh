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
echo "[1/5] 导入壁纸包到图库"
GALLERY="$HOME/Pictures/PanoWallpaper"
mkdir -p "$GALLERY"
if [ -d "wallpapers" ] && ls wallpapers/*.jpg >/dev/null 2>&1; then
    COUNT=$(ls wallpapers/*.jpg | wc -l | tr -d ' ')
    cp wallpapers/*.jpg "$GALLERY/" 2>/dev/null || true
    echo "  已导入 $COUNT 张壁纸 → 图库 $GALLERY"
    if [ ! -f "screensaver/Assets/pano.jpg" ]; then
        FIRST=$(ls wallpapers/*.jpg | head -1)
        cp "$FIRST" "screensaver/Assets/pano.jpg"
        echo "  已设默认壁纸：$(basename "$FIRST")（菜单栏「选择壁纸」可随时换）"
    else
        echo "  （检测到已有全景图 pano.jpg，保留为默认）"
    fi
else
    echo "  （未附带壁纸包，跳过；可自行把全景图放进 $GALLERY）"
fi

echo ""
echo "[2/5] 编译并安装屏保（PanoScreenSaver.saver）"
screensaver/build_screensaver.sh --install

echo ""
echo "[3/5] 编译并安装菜单栏控制工具（PanoControl）"
menubar/build.sh --install

echo ""
echo "[4/5] 启用「屏保作为壁纸」"
SAVER="$HOME/Library/Screen Savers/PanoScreenSaver.saver"
python3 scripts/wallpaper.py enable "$SAVER"
echo "重启壁纸进程以生效……"
killall WallpaperAgent legacyScreenSaver 2>/dev/null || true
sleep 3

echo ""
echo "[5/5] 写入默认参数并启动菜单栏工具"
killall PanoControl 2>/dev/null || true
open "$HOME/Applications/PanoControl.app"

echo ""
echo "=========================================================="
echo "  安装完成！"
echo ""
echo "  · 壁纸已切换为 360° 全景旋转壁纸（默认 6°/s 顺时针）"
echo "  · 调整速度/方向/视角/视野：点菜单栏「全景壁纸」图标"
echo "  · 切换壁纸：菜单栏「选择壁纸图片…」（图库在 ~/Pictures/PanoWallpaper/）"
echo "  · 添加自己的全景图：放进图库目录后即可在「选择壁纸」里换"
echo "  · 卸载：运行 ./uninstall.sh"
echo "=========================================================="

if [ "$MAJOR" -lt 26 ] 2>/dev/null; then
    echo ""
    echo "提示: 你用的 macOS $VER。若上方壁纸切换不生效，"
    echo "      可在「系统设置 → 屏幕保护程序」里手动点「用作墙纸」试试。"
fi
