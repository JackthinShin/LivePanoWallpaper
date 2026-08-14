#!/bin/bash
# 发布打包：构建组件 → 主 zip（源码 + 壁纸包）+ update.zip（预编译产物，供「检查更新」用）。
# 用法: ./scripts/build_release.sh
# 输出: release/LivePanoWallpaper-<版本>-macOS.zip 与 release/update-<版本>.zip
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
VERSION="$(plutil -p menubar/Info.plist | awk -F'"' '/CFBundleShortVersionString/{print $4}')"
TAG="v$VERSION"
REL="$ROOT/release"
mkdir -p "$REL"

echo "========== 发布 v$VERSION =========="

echo "=== 1. 构建组件 ==="
screensaver/build_screensaver.sh 2>&1 | tail -1
menubar/build.sh 2>&1 | tail -1

echo "=== 2. 主 zip（源码 + 壁纸包）==="
rm -rf /tmp/lpw-rel && mkdir -p /tmp/lpw-rel
git archive --format=tar --prefix=LivePanoWallpaper/ HEAD | tar -x -C /tmp/lpw-rel
cp -R wallpapers /tmp/lpw-rel/LivePanoWallpaper/wallpapers 2>/dev/null || true
(cd /tmp/lpw-rel && zip -rq "$REL/LivePanoWallpaper-$TAG-macOS.zip" LivePanoWallpaper)

echo "=== 3. update.zip（预编译 saver/app + 壁纸包 + 安装脚本）==="
rm -rf /tmp/lpw-upd && mkdir -p /tmp/lpw-upd/wallpapers
cp -R screensaver/build/PanoScreenSaver.saver /tmp/lpw-upd/
cp -R menubar/build/PanoControl.app /tmp/lpw-upd/
cp wallpapers/*.jpg /tmp/lpw-upd/wallpapers/ 2>/dev/null || true
cp scripts/update_install.sh /tmp/lpw-upd/
(cd /tmp/lpw-upd && zip -rq "$REL/update-$TAG.zip" . -x "*.DS_Store")

echo ""
echo "========== 产出 =========="
ls -la "$REL" | awk '{print "  " $5/1e6 " MB  " $NF}'
echo ""
echo "上传（构建后手动执行）:"
echo "  gh release create $TAG '$REL/LivePanoWallpaper-$TAG-macOS.zip' '$REL/update-$TAG.zip' --title '...' --notes '...'"
