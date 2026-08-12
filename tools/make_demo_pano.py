#!/usr/bin/env python3
"""生成仓库内置演示全景图 demo_pano.jpg（等距圆柱投影，360° 无缝）。

黄昏山景：顶部深蓝紫渐变到地平线暖橙，太阳低垂，三层山脉剪影。
等距图贴球内壁要求 x=0 与 x=W 连续，山脉用整频正弦叠加保证无缝。
用途：用户克隆仓库但没有自己的全景图时，也能直接出图看效果。

用法: python3 make_demo_pano.py [输出路径，默认 ../screensaver/Assets/demo_pano.jpg]
"""
import os
import random
import math
from PIL import Image, ImageDraw

W, H = 4096, 2048
HORIZON = int(H * 0.52)      # 地平线位置（画面 52% 高度）
OUT = os.path.join(os.path.dirname(__file__), "..", "screensaver", "Assets", "demo_pano.jpg")
random.seed(20260813)


def periodic_noise(wave_terms, n):
    """整频正弦叠加，n 个点，返回 [-1, 1] 归一化的周期序列（x=0 与 x=n 连续）。"""
    xs = [i / n * 2 * math.pi for i in range(n)]
    s = [0.0] * n
    norm = 0.0
    for amp, k, phase in wave_terms:
        for i, x in enumerate(xs):
            s[i] += amp * math.sin(k * x + phase)
        norm += amp
    return [v / norm for v in s]


# ---------- 1. 天空渐变（顶部深蓝紫 → 地平线暖橙），带一条大气辉光 ----------
sky = Image.new("RGB", (W, H))
for y in range(H):
    if y <= HORIZON:
        t = y / max(HORIZON, 1)
        # 顶部 (28, 20, 62) → 地平线 (252, 168, 96)，接近地平线更快变暖
        r = int(28 + (252 - 28) * t ** 1.1)
        g = int(20 + (168 - 20) * t ** 1.5)
        b = int(62 + (96 - 62) * t ** 2.2)
    else:
        # 地面：随深度变暗的冷色
        d = (y - HORIZON) / (H - HORIZON)
        r, g, b = int(38 - 26 * d), int(30 - 18 * d), int(42 - 26 * d)
    sky.paste((r, g, b), (0, y, W, y + 1))

# 大气辉光：地平线上方一条暖色亮带
glow = ImageDraw.Draw(sky)
for k in range(14):
    a = int(36 * (1 - k / 14) ** 2)     # 越靠近地平线越亮
    y = HORIZON - k * 6
    if y >= 0:
        glow.rectangle((0, y, W, y + 5), fill=(255, 200, 140, 0))   # RGB
        sky.paste(tuple(int(c * (1 - a / 100)) for c in (255, 200, 140)), (0, y, W, y + 5))

# ---------- 2. 太阳（低垂暖日 + 光晕） ----------
sun_x, sun_y = int(W * 0.30), HORIZON - 40
sun_r = 46
sun_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
sd = ImageDraw.Draw(sun_layer)
for r in range(sun_r * 3, sun_r, -1):
    alpha = int(70 * (1 - r / (sun_r * 3)) ** 2)
    rr = r
    sd.ellipse((sun_x - rr, sun_y - rr, sun_x + rr, sun_y + rr),
               fill=(255, 200, 130, alpha))
sd.ellipse((sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r),
           fill=(255, 228, 160, 255))
sky = Image.alpha_composite(sky.convert("RGBA"), sun_layer).convert("RGB")

# ---------- 3. 山脉剪影（远 → 近，近处更暗更高遮挡） ----------
def ridge_layer(base, amp, terms, color):
    noise = periodic_noise(terms, W)
    draw = ImageDraw.Draw(sky)
    # 多边形：沿山脊线走，然后沿画面底边闭合
    poly = [(0, H)]
    for x in range(W):
        depth = base + amp * (noise[x] + 1) / 2
        poly.append((x, HORIZON + depth))
    poly.append((W - 1, H))
    draw.polygon(poly, fill=color)

# 远山：低、淡紫，波长长（大起伏）
ridge_layer(20, 70,
            [(0.5, 3, 0.3), (0.3, 7, 1.2), (0.2, 11, 2.6)], (150, 112, 158))
# 中山：更高、深紫
ridge_layer(70, 90,
            [(0.5, 5, 0.8), (0.3, 9, 2.2), (0.2, 15, 0.5)], (84, 62, 108))
# 近山：最高、近黑
ridge_layer(150, 120,
            [(0.5, 4, 1.1), (0.3, 8, 2.9), (0.2, 13, 1.7)], (34, 28, 54))

# ---------- 4. 稀疏晨星（天空上部） ----------
star = ImageDraw.Draw(sky)
for _ in range(36):
    x = random.randint(0, W - 1)
    y = random.randint(0, int(HORIZON * 0.55))
    b = random.randint(120, 235)
    star.ellipse((x, y, x + 2, y + 2), fill=(b, b, min(255, b + 18)))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
sky.save(OUT, "JPEG", quality=86, optimize=True)
print(f"saved {os.path.abspath(OUT)}  {os.path.getsize(OUT)/1024:.0f} KB  ({W}x{H})")
