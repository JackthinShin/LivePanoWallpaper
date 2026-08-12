#!/bin/bash
# 一键编译打包 LivePanoWallpaper.app
set -euo pipefail
cd "$(dirname "$0")"

APP="LivePanoWallpaper"
BUNDLE="build/${APP}.app"
BIN="${BUNDLE}/Contents/MacOS/${APP}"

rm -rf "$BUNDLE"
mkdir -p "$(dirname "$BIN")" "${BUNDLE}/Contents/Resources"

echo "==> 编译 (swiftc -O)"
swiftc -O main.swift PanoScene.swift Support.swift -o "$BIN"

echo "==> 拷贝 Info.plist 与资源"
cp Info.plist "${BUNDLE}/Contents/Info.plist"
cp Assets/pano.jpg "${BUNDLE}/Contents/Resources/pano.jpg"

echo "==> 临时签名（本机运行）"
codesign --force -s - "$BUNDLE"

echo
echo "构建完成: $BUNDLE"
echo "启动: open '$BUNDLE'"
