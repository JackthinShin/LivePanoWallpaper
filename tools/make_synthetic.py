#!/usr/bin/env python3
"""生成带方向标识的合成等距图，用于校准 PanoScene 的贴图方向。

颜色约定（判断贴图方向用的基准）：
- 上半（北半球/天）: 红 (200,70,70)
- 下半（南半球/地）: 蓝 (50,70,210)
- 经度 0  的竖直色条: 白
- 经度 -90 的竖直色条: 绿
- 经度 +90 的竖直色条: 黄
"""
from PIL import Image

W, H = 1024, 512
img = Image.new('RGB', (W, H))
px = img.load()

for y in range(H):
    lat = 90 - y / H * 180          # y=0 是 +90°（天顶）
    for x in range(W):
        px[x, y] = (200, 70, 70) if lat > 0 else (50, 70, 210)

def stripe(cx, color, width=12):
    for y in range(H):
        for x in range(cx - width // 2, cx + width // 2):
            if 0 <= x < W:
                px[x, y] = color

stripe(int((0 + 180) / 360 * W), (255, 255, 255))      # 经度 0
stripe(int((-90 + 180) / 360 * W), (0, 255, 0))        # 经度 -90
stripe(int((90 + 180) / 360 * W), (255, 255, 0))       # 经度 +90

img.save('/tmp/synth_pano.png')
print('saved /tmp/synth_pano.png')
