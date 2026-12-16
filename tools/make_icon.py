#!/usr/bin/env python3
"""生成 Galaxy Buds 应用图标（1024x1024，不透明 PNG）。

设计：靛蓝到天蓝的对角渐变底，一对白色耳机（圆形耳塞头加向下的柄），
耳塞头上有深色扬声器网罩，柄上一点薄荷绿指示灯，下方有柔和投影。
用有向距离场渲染，需要 numpy 和 Pillow。

用法：python tools/make_icon.py App/Assets.xcassets/AppIcon.appiconset/icon-1024.png
"""
import sys

import numpy as np
from PIL import Image

SIZE = 1024


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def sd_circle(x, y, cx, cy, r):
    return np.hypot(x - cx, y - cy) - r


def sd_capsule(x, y, ax, ay, bx, by, ra, rb):
    """两端半径不同的胶囊（锥形柄）。"""
    pax, pay = x - ax, y - ay
    bax, bay = bx - ax, by - ay
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay), 0.0, 1.0)
    r = ra + (rb - ra) * h
    return np.hypot(pax - bax * h, pay - bay * h) - r


def smin(a, b, k):
    """平滑并集，让耳塞头和柄自然连在一起。"""
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def cover(alpha):
    return alpha[..., None]


def bud(x, y, flip):
    """一只耳机。flip=True 为左耳（水平镜像）。"""
    if flip:
        x = 1.0 - x
    head = sd_circle(x, y, 0.655, 0.405, 0.150)
    stem = sd_capsule(x, y, 0.700, 0.470, 0.685, 0.790, 0.060, 0.043)
    return smin(head, stem, 0.06)


def render():
    ys, xs = np.mgrid[0:SIZE, 0:SIZE]
    x = (xs + 0.5) / SIZE
    y = (ys + 0.5) / SIZE
    px = 1.0 / SIZE

    # 背景：对角渐变 + 左上高光 + 四角压暗
    t = np.clip((x * 0.55 + y * 0.75) / 1.3, 0, 1)
    top = np.array([0.20, 0.14, 0.58])
    bottom = np.array([0.09, 0.58, 0.96])
    img = top + (bottom - top) * t[..., None]
    glow = np.exp(-(((x - 0.25) ** 2) + ((y - 0.18) ** 2)) / 0.10)
    img = img + cover(glow * 0.22)
    vignette = smoothstep(0.55, 1.05, np.hypot(x - 0.5, y - 0.5))
    img = img * (1 - cover(vignette * 0.25))

    # 双耳机整体形状
    right = bud(x, y, False)
    left = bud(x, y, True)

    # 投影：整体下移并模糊
    shadow = bud(x, y - 0.030, False)
    shadow = np.minimum(shadow, bud(x, y - 0.030, True))
    shadow_a = 1 - smoothstep(-0.02, 0.08, shadow)
    img = img * (1 - cover(shadow_a * 0.40))

    # 耳机本体：白色，左上亮、右下略灰蓝
    for flip, sd in ((False, right), (True, left)):
        alpha = np.clip(0.5 - sd / px, 0, 1)
        gx = (1.0 - x) if flip else x
        shade = 1.0 - 0.16 * smoothstep(0.30, 0.95, (gx - 0.5) * 0.9 + (y - 0.25) * 0.9)
        body = np.stack([shade * 0.99, shade * 0.99, np.minimum(1.0, shade * 1.02 + 0.02)], axis=-1)
        img = img * (1 - cover(alpha)) + body * cover(alpha)

        # 扬声器网罩：偏向内侧的深色圆，带一圈浅边
        cx, cy = 0.640, 0.405
        dx = (1.0 - x) if flip else x
        disc = sd_circle(dx, y, cx, cy, 0.078)
        ring = np.abs(sd_circle(dx, y, cx, cy, 0.092)) - 0.004
        disc_a = np.clip(0.5 - disc / px, 0, 1)
        lift = np.clip(1.0 - np.hypot(dx - (cx - 0.02), y - (cy - 0.03)) / 0.12, 0, 1)
        mesh = np.array([0.09, 0.10, 0.30]) + cover(lift * 0.22)
        img = img * (1 - cover(disc_a * alpha)) + mesh * cover(disc_a * alpha)
        ring_a = np.clip(0.5 - ring / px, 0, 1) * 0.35 * alpha
        img = img * (1 - cover(ring_a)) + np.array([0.55, 0.60, 0.95]) * cover(ring_a)

        # 柄上的指示灯
        led = sd_circle(dx, y, 0.696, 0.640, 0.014)
        led_a = np.clip(0.5 - led / px, 0, 1) * alpha
        img = img * (1 - cover(led_a)) + np.array([0.30, 0.90, 0.62]) * cover(led_a)

    out = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    return Image.fromarray(out, "RGB")


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"
    render().save(target, optimize=True)
    print("已生成", target)
