#!/bin/bash
# 构建并安装全景壁纸屏保 PanoScreenSaver.saver
# 用法: ./build_screensaver.sh [--install]
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"
BUNDLE="build/PanoScreenSaver.saver"
OUT_DIR="$HOME/Library/Screen Savers/PanoScreenSaver.saver"

echo "=== 1. 编译 PanoScreenSaver.saver ==="
rm -rf build/PanoScreenSaver.saver
mkdir -p "$BUNDLE/Contents/MacOS"
mkdir -p "$BUNDLE/Contents/Resources"

swiftc \
    -O \
    -emit-library \
    -Xlinker -bundle \
    -Xlinker -undefined -Xlinker dynamic_lookup \
    -module-name PanoScreenSaver \
    -framework AppKit -framework SceneKit -framework ScreenSaver -framework ImageIO -framework Metal \
    -o "$BUNDLE/Contents/MacOS/PanoScreenSaver" \
    "$ROOT/PanoScene.swift" \
    PanoScreenSaverView.swift

echo "=== 2. 复制全景图到 Resources ==="
if [ -f "$ROOT/Assets/pano.jpg" ]; then
    cp "$ROOT/Assets/pano.jpg" "$BUNDLE/Contents/Resources/"
    echo "已复制 Assets/pano.jpg"
else
    echo "警告: 未找到 Assets/pano.jpg，屏保将用兜底图"
fi

echo "=== 3. 写 Info.plist ==="
cat > "$BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleExecutable</key><string>PanoScreenSaver</string>
    <key>CFBundleIdentifier</key><string>com.livepano.screensaver</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>全景壁纸</string>
    <key>CFBundlePackageType</key><string>BNDL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>PanoScreenSaverView</string>
</dict>
</plist>
EOF

echo "=== 4. 签名（ad-hoc）==="
codesign --force --sign - "$BUNDLE"

if [ "${1:-}" = "--install" ]; then
    echo "=== 5. 安装到 ~/Library/Screen Savers/ ==="
    rm -rf "$OUT_DIR"
    cp -R "$BUNDLE" "$OUT_DIR"
    echo "已安装: $OUT_DIR"
    echo "macOS 26 已移除「使用屏幕保护程序作为墙纸」开关，需改壁纸库 Index.plist 启用（见 README「屏保方案」章节）。"
else
    echo "构建完成: $BUNDLE （加 --install 安装）"
fi
