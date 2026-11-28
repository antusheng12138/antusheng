#!/usr/bin/env python3
"""生成「安徒生」应用图标（纯标准库，无依赖）。

输出 assets/icon/ic_launcher.png（512x512，方形，含渐变与金色播放键）。
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "icon", "ic_launcher.png")

SIZE = 512
SS = 2  # 超采样倍数


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def inside_triangle(px, py, pts):
    (x1, y1), (x2, y2), (x3, y3) = pts
    d1 = (px - x2) * (y1 - y2) - (x1 - x2) * (py - y2)
    d2 = (px - x3) * (y2 - y3) - (x2 - x3) * (py - y3)
    d3 = (px - x1) * (y3 - y1) - (x3 - x1) * (py - y1)
    has_neg = (d1 < 0) or (d2 < 0) or (d3 < 0)
    has_pos = (d1 > 0) or (d2 > 0) or (d3 > 0)
    return not (has_neg and has_pos)


def render(w, h):
    px = [[(0, 0, 0) for _ in range(w)] for _ in range(h)]
    bg_top = (22, 25, 34)
    bg_bot = (8, 9, 13)
    gold_top = (255, 205, 120)
    gold_bot = (233, 155, 55)
    cx, cy = w / 2, h / 2
    tri = ((cx - 58, cy - 84), (cx - 58, cy + 84), (cx + 96, cy))

    for y in range(h):
        t = y / max(1, h - 1)
        bg = lerp(bg_top, bg_bot, t)
        for x in range(w):
            # 背景：斜向渐变 + 中心光晕
            d = math.hypot(x - cx, y - cy) / (w * 0.72)
            glow = max(0.0, 1.0 - d) ** 2 * 0.10
            r = min(255, int(bg[0] * (1 + glow)))
            g = min(255, int(bg[1] * (1 + glow)))
            b = min(255, int(bg[2] * (1 + glow)))
            col = (r, g, b)
            # 金色圆环
            ring_r = w * 0.335
            dist = math.hypot(x - cx, y - cy)
            if abs(dist - ring_r) < w * 0.022:
                gt = y / max(1, h - 1)
                col = lerp(gold_top, gold_bot, gt)
            # 播放三角
            if inside_triangle(x, y, tri):
                gt = (y - (cy - 84)) / 168.0
                col = lerp(gold_top, gold_bot, max(0.0, min(1.0, gt)))
            px[y][x] = col
    return px


def resample(px, w, h, tw, th):
    out = []
    for y in range(th):
        y0 = y * h // th
        y1 = max(y0 + 1, (y + 1) * h // th)
        row = []
        for x in range(tw):
            x0 = x * w // tw
            x1 = max(x0 + 1, (x + 1) * w // tw)
            rs = gs = bs = n = 0
            for yy in range(y0, y1):
                line = px[yy]
                for xx in range(x0, x1):
                    r, g, b = line[xx]
                    rs += r
                    gs += g
                    bs += b
                    n += 1
            row.append((rs // n, gs // n, bs // n))
        out.append(row)
    return out


def write_png(path, rows, w, h):
    raw = bytearray()
    for row in rows:
        raw.append(0)
        for r, g, b in row:
            raw.extend((r, g, b))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as fp:
        fp.write(png)


def main():
    w = SIZE * SS
    big = render(w, w)
    base = resample(big, w, w, 512, 512)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    write_png(OUT, base, 512, 512)
    print("wrote", OUT)

    for size in (48, 72, 96, 144, 192):
        rows = resample(base, 512, 512, size, size)
        p = os.path.join(os.path.dirname(OUT), f"ic_launcher_{size}.png")
        write_png(p, rows, size, size)
        print("wrote", p)


if __name__ == "__main__":
    main()
