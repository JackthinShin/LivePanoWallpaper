#!/usr/bin/env python3
"""分析 orient_test 输出的帧，判断每个 flip 组合的方向是否正确。

正确判据：
  top  ≈ 红 (R 通道高)        → 天在上面
  bot  ≈ 蓝 (B 通道高)        → 地在下面
  lon0 中心 ≈ 白 (RGB 都高)   → 经度 0 在画面中心（未镜像）
  lon90 中心 ≈ 黄 (R,G 高,B低) → 经度 +90 在画面中心（未镜像）
"""
import os
import sys
from PIL import Image

root = sys.argv[1] if len(sys.argv) > 1 else '/tmp/orient_out'

for combo in sorted(os.listdir(root)):
    d = os.path.join(root, combo)
    if not os.path.isdir(d):
        continue
    parts = []
    for f in ('lon0', 'lon90'):
        p = os.path.join(d, f + '.png')
        if not os.path.exists(p):
            parts.append(f'{f}:MISSING')
            continue
        im = Image.open(p).convert('RGB')
        w, h = im.size
        top = im.crop((0, 0, w, max(1, h // 5))).resize((1, 1)).getpixel((0, 0))
        bot = im.crop((0, h - h // 5, w, h)).resize((1, 1)).getpixel((0, 0))
        cx, cy = w // 2, h // 2
        cen = im.crop((cx - 12, cy - 12, cx + 12, cy + 12)).resize((1, 1)).getpixel((0, 0))
        parts.append(f'{f}: top={top} bot={bot} cen={cen}')
    print(combo, ' | '.join(parts))
