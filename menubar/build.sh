#!/bin/bash
# 构建并安装全景壁纸菜单栏控制工具
# 用法: ./build.sh [--install]
set -euo pipefail

cd "$(dirname "$0")"
# 构建到 /tmp：避开 iCloud 同步给项目文件加的扩展属性（否则 codesign 报 resource fork 失败）
BUILD="/tmp/pano-build/PanoControl.app"
OUT="$HOME/Applications/PanoControl.app"

echo "=== 1. 编译 ==="
rm -rf /tmp/pano-build
mkdir -p "$BUILD/Contents/MacOS"
swiftc -O -o "$BUILD/Contents/MacOS/PanoControl" main.swift TiltSensor.swift SensorWriter.swift GalleryWindow.swift Updater.swift -framework AppKit -framework IOKit
cp Info.plist "$BUILD/Contents/Info.plist"

echo "=== 2. 签名（ad-hoc，/tmp 无 iCloud xattr）==="
codesign --force --sign - "$BUILD"

if [ "${1:-}" = "--install" ]; then
    echo "=== 3. 安装到 ~/Applications ==="
    rm -rf "$OUT"
    cp -R "$BUILD" "$OUT"
    echo "已安装: $OUT"
    echo "运行: open $OUT"
else
    echo "构建完成: $BUILD （加 --install 安装到 ~/Applications）"
fi
