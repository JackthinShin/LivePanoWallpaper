#!/bin/bash
# 【已归档】窗口方案（台前调度下会被 Event Shield 挡住）一键编译打包 LivePanoWallpaper.app
# 仅作历史参考，不再维护。当前方案见仓库根目录 install.sh（屏保方案）。
# 依赖共享代码与全景图位于 ../screensaver/ 下。
set -euo pipefail
cd "$(dirname "$0")"

APP="LivePanoWallpaper"
BUNDLE="build/${APP}.app"
BIN="${BUNDLE}/Contents/MacOS/${APP}"

rm -rf "$BUNDLE"
mkdir -p "$(dirname "$BIN")" "${BUNDLE}/Contents/Resources"

echo "==> 编译 (swiftc -O)"
swiftc -O main.swift ../screensaver/PanoScene.swift Support.swift -o "$BIN"

echo "==> 拷贝 Info.plist 与资源"
cp Info.plist "${BUNDLE}/Contents/Info.plist"
cp ../screensaver/Assets/pano.jpg "${BUNDLE}/Contents/Resources/pano.jpg"

echo "==> 临时签名（本机运行）"
codesign --force -s - "$BUNDLE"

echo
echo "构建完成: $BUNDLE"
echo "启动: open '$BUNDLE'"
