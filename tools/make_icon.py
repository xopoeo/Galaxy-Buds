#!/usr/bin/env python3
"""生成 Galaxy Buds 应用图标：浅色、深色、单色（Tinted）三个 1024x1024 不透明 PNG。

设计：一只倾斜的耳机（圆润的耳塞头加锥形柄），右上方三道声波。
浅色为蓝紫渐变底配白色耳机，深色为近黑底配发光的蓝青色，单色为纯灰度，交给系统着色。
用有向距离场渲染，需要 numpy 和 Pillow。

用法：python tools/make_icon.py App/Assets.xcassets/AppIcon.appiconset
"""
import math
import os
import sys

import numpy as np
from PIL import Image

SIZE = 1024
TILT = math.radians(16)          # 耳机整体倾斜角
CENTER = (0.43, 0.43)            # 耳塞头中心


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def sd_circle(x, y, cx, cy, r):
    return np.hypot(x - cx, y - cy) - r


def sd_capsule(x, y, ax, ay, bx, by, ra, rb):
    pax, pay = x - ax, y - ay
    bax, bay = bx - ax, by - ay
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay), 0.0, 1.0)
    r = ra + (rb - ra) * h
    return np.hypot(pax - bax * h, pay - bay * h) - r


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def sd_arc(x, y, cx, cy, r, half_width, a0, a1):
    """圆弧，角度单位弧度，y 向下，负角度朝上。"""
    dx, dy = x - cx, y - cy
    ang = np.arctan2(dy, dx)
    inside = (ang >= a0) & (ang <= a1)
    radial = np.abs(np.hypot(dx, dy) - r) - half_width
    e0 = np.hypot(x - (cx + r * math.cos(a0)), y - (cy + r * math.sin(a0))) - half_width
    e1 = np.hypot(x - (cx + r * math.cos(a1)), y - (cy + r * math.sin(a1))) - half_width
    return np.where(inside, radial, np.minimum(e0, e1))


def local_coords(x, y):
    """世界坐标转为耳机局部坐标：原点在耳塞头中心，局部 +y 朝柄的方向。"""
    dx, dy = x - CENTER[0], y - CENTER[1]
    c, s = math.cos(TILT), math.sin(TILT)
    return dx * c + dy * s, -dx * s + dy * c


def bud_sdf(x, y, offset_y=0.0):
    lx, ly = local_coords(x, y - offset_y)
    head = sd_circle(lx, ly, 0.0, 0.0, 0.200)
    stem = sd_capsule(lx, ly, 0.06, 0.08, 0.06, 0.36, 0.105, 0.062)
    return smin(head, stem, 0.10)


def cover(a):
    return a[..., None]


def mix(img, color, alpha):
    return img * (1 - cover(alpha)) + np.asarray(color) * cover(alpha)


PALETTES = {
    "light": dict(
        top=(0.24, 0.16, 0.66), bottom=(0.10, 0.52, 0.96), glow=0.22, vignette=0.22,
        bud_light=(1.0, 1.0, 1.0), bud_dark=(0.80, 0.84, 0.96), mesh=(0.09, 0.10, 0.32),
        wave=(1.0, 1.0, 1.0), wave_alpha=(0.95, 0.65, 0.38), led=(0.30, 0.90, 0.62), shadow=0.40,
    ),
    "dark": dict(
        top=(0.06, 0.07, 0.17), bottom=(0.015, 0.02, 0.06), glow=0.0, vignette=0.0,
        bud_light=(0.97, 0.98, 1.0), bud_dark=(0.62, 0.68, 0.88), mesh=(0.05, 0.06, 0.20),
        wave=(0.35, 0.82, 0.98), wave_alpha=(1.0, 0.70, 0.42), led=(0.30, 0.95, 0.66), shadow=0.55,
    ),
    "tinted": dict(
        top=(0.0, 0.0, 0.0), bottom=(0.0, 0.0, 0.0), glow=0.0, vignette=0.0,
        bud_light=(1.0, 1.0, 1.0), bud_dark=(0.62, 0.62, 0.62), mesh=(0.14, 0.14, 0.14),
        wave=(0.9, 0.9, 0.9), wave_alpha=(1.0, 0.68, 0.40), led=(0.85, 0.85, 0.85), shadow=0.0,
    ),
}


def render(variant):
    p = PALETTES[variant]
    ys, xs = np.mgrid[0:SIZE, 0:SIZE]
    x = (xs + 0.5) / SIZE
    y = (ys + 0.5) / SIZE
    px = 1.0 / SIZE

    # 背景
    t = np.clip((x * 0.45 + y * 0.85) / 1.3, 0, 1)
    top, bottom = np.array(p["top"]), np.array(p["bottom"])
    img = top + (bottom - top) * t[..., None]
    if variant == "light":
        glow = np.exp(-(((x - 0.22) ** 2) + ((y - 0.16) ** 2)) / 0.10)
        img = img + cover(glow * p["glow"])
        vignette = smoothstep(0.55, 1.05, np.hypot(x - 0.5, y - 0.5))
        img = img * (1 - cover(vignette * p["vignette"]))
    elif variant == "dark":
        halo = np.exp(-(((x - CENTER[0]) ** 2) + ((y - CENTER[1]) ** 2)) / 0.075)
        img = mix(img, (0.16, 0.30, 0.78), halo * 0.55)

    sd = bud_sdf(x, y)

    # 投影
    if p["shadow"] > 0:
        shadow = bud_sdf(x, y, offset_y=-0.035)
        img = img * (1 - cover((1 - smoothstep(-0.02, 0.10, shadow)) * p["shadow"]))

    # 声波
    for radius, alpha in zip((0.27, 0.35, 0.43), p["wave_alpha"]):
        arc = sd_arc(x, y, CENTER[0], CENTER[1], radius, 0.0145, math.radians(-68), math.radians(-6))
        img = mix(img, p["wave"], np.clip(0.5 - arc / px, 0, 1) * alpha)

    # 耳机本体
    alpha = np.clip(0.5 - sd / px, 0, 1)
    lx, ly = local_coords(x, y)
    shade = smoothstep(-0.25, 0.45, lx * 0.55 + ly * 0.85)
    light, dark = np.array(p["bud_light"]), np.array(p["bud_dark"])
    body = light + (dark - light) * cover(shade * 0.85)
    # 左上高光
    spec = np.exp(-(((lx + 0.09) ** 2) / 0.006 + ((ly + 0.10) ** 2) / 0.004))
    body = body + cover(spec * 0.35)
    img = img * (1 - cover(alpha)) + np.clip(body, 0, 1) * cover(alpha)

    # 扬声器网罩和边圈
    mesh = sd_circle(lx, ly, 0.02, -0.01, 0.062)
    ring = np.abs(sd_circle(lx, ly, 0.02, -0.01, 0.100)) - 0.0035
    inner = np.array(p["mesh"]) + cover(np.clip(1 - np.hypot(lx - 0.02, ly + 0.03) / 0.14, 0, 1) * 0.16)
    mesh_a = np.clip(0.5 - mesh / px, 0, 1) * alpha
    img = img * (1 - cover(mesh_a)) + inner * cover(mesh_a)
    ring_a = np.clip(0.5 - ring / px, 0, 1) * 0.35 * alpha
    img = mix(img, (0.55, 0.60, 0.95) if variant != "tinted" else (0.6, 0.6, 0.6), ring_a)

    # 指示灯
    led = sd_circle(lx, ly, 0.06, 0.27, 0.016)
    img = mix(img, p["led"], np.clip(0.5 - led / px, 0, 1) * alpha)

    if variant == "tinted":
        gray = img.mean(axis=-1, keepdims=True)
        img = np.repeat(gray, 3, axis=-1)

    out = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    return Image.fromarray(out, "RGB")


FILES = {"light": "icon-1024.png", "dark": "icon-dark.png", "tinted": "icon-tinted.png"}

if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(target, exist_ok=True)
    for variant, name in FILES.items():
        path = os.path.join(target, name)
        render(variant).save(path, optimize=True)
        print("已生成", path)
