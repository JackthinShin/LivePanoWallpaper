#!/bin/bash
# 构建并安装全景壁纸菜单栏控制工具
# 用法: ./build.sh [--install]
set -euo pipefail

cd "$(dirname "$0")"
APP="build/PanoControl.app"
OUT="$HOME/Applications/PanoControl.app"

echo "=== 1. 编译 ==="
rm -rf build/PanoControl.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/PanoControl" main.swift TiltSensor.swift SensorWriter.swift GalleryWindow.swift -framework AppKit -framework IOKit
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

if [ "${1:-}" = "--install" ]; then
    echo "=== 2. 安装到 ~/Applications ==="
    rm -rf "$OUT"
    cp -R "$APP" "$OUT"
    echo "已安装: $OUT"
    echo "运行: open $OUT"
else
    echo "构建完成: $APP （加 --install 安装到 ~/Applications）"
fi
