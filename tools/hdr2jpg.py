#!/usr/bin/env python3
"""HDR 全景图 → 等距柱状 jpg（Reinhard tone mapping，保留彩色）。

Radiance .hdr 是高动态范围线性 RGB，直接压缩会过曝/灰度。
这里先用 ImageMagick 转成 32 位浮点 TIFF（保留 HDR 线性值），
再用 numpy 做 Reinhard 色调映射：压缩动态范围的同时按亮度比例保留每像素色度。

用法: python3 hdr2jpg.py <input.hdr> <output.jpg> [曝光倍率，默认 1.0]
依赖: ImageMagick(magick) + numpy + Pillow
"""
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image


def read_pfm(path):
    """解析 PFM（Portable Float Map）为 numpy float32 数组。
    格式: 头行 'PF'/'Pf' + 可选注释行 + 尺寸 + scale(负=小端) + 原始 float32。
    ImageMagick 会在头后插入一行 '#?RADIANCE' 注释，需跳过。"""
    with open(path, "rb") as f:
        header = f.readline().strip()
        line = f.readline().strip()
        while line.startswith(b"#"):     # 跳过 ImageMagick 注释
            line = f.readline().strip()
        w, h = map(int, line.split())
        scale = float(f.readline().strip())
        data = np.frombuffer(f.read(), dtype=np.float32)
        if scale > 0:                    # 正 scale = big-endian
            data = data.byteswap()
    data = data.reshape(h, w, 3 if header == b"PF" else 1)
    # ImageMagick 的 PFM 输出是自下而上的行序，翻转为标准 top-down
    return np.flipud(data)


def hdr2jpg(hdr_path, jpg_path, exposure=1.0, quality=92):
    # 1. ImageMagick: .hdr -> PFM（32-bit float，保留线性 HDR 值）
    tmp = tempfile.mktemp(suffix=".pfm")
    try:
        subprocess.run(["magick", hdr_path, tmp], check=True, capture_output=True)
        arr = read_pfm(tmp)
    except subprocess.CalledProcessError as e:
        sys.exit(f"magick 转换失败: {e.stderr.decode(errors='replace')}")
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)

    if arr.shape[-1] == 1:       # 单通道 -> RGB
        arr = np.repeat(arr, 3, axis=-1)
    arr *= exposure

    # 3. Reinhard 色调映射（保留色度）
    rgb = np.maximum(arr, 0.0)
    L = rgb @ np.array([0.2126, 0.7152, 0.0722])          # 亮度
    Lw = float(np.exp(np.mean(np.log(np.maximum(L, 1e-8)))))  # 场景平均亮度（对数均值）
    Ls = L * (0.18 / max(Lw, 1e-8))                        # 曝光归一（key=0.18）
    Ld = Ls / (1.0 + Ls)                                   # Reinhard 压缩
    scale = Ld / np.maximum(L, 1e-8)
    out = rgb * scale[..., None]                           # 每通道按亮度比例，保留颜色

    # 4. 归一 + gamma 到 sRGB 感知
    p99 = float(np.percentile(out, 99.5))
    if p99 > 1e-8:
        out = out / p99
    out = np.clip(out, 0, 1) ** (1 / 2.2)                  # 线性 -> sRGB 感知（约 2.2）
    img = Image.fromarray((out * 255).astype(np.uint8), "RGB")
    img.save(jpg_path, quality=quality)
    print(f"✓ {os.path.basename(jpg_path)}  ({img.size[0]}x{img.size[1]})")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    exp = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
    hdr2jpg(sys.argv[1], sys.argv[2], exposure=exp)
