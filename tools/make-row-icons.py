#!/usr/bin/env python3
"""Draws the two buttons of a companion's row as 64x64 TGAs in the addon folder: row-never.tga (a coin, crossed out: never
sell) and row-later.tga (a clock: skip for now). Shown at 20 px, so the shapes are few and thick, with a dark edge.
Pure Python (no Pillow): `python3 tools/make-row-icons.py [preview.png]`. A new or changed texture needs a full game restart.
"""
import math, os, struct, sys, zlib

N, SS = 64, 4
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
EDGE = (24, 16, 8)

def mix(a, b, t):
    t = min(1.0, max(0.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))

def seg(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)

def never(x, y):
    r = math.hypot(x, y)
    ban = min(abs(r - 0.76) - 0.13, max(seg(x, y, -0.54, -0.54, 0.54, 0.54) - 0.13, r - 0.80))
    if ban < 0:
        return mix((240, 86, 60), (168, 34, 24), (y + 1) / 2)
    if ban < 0.08:
        return EDGE
    if r < 0.66:   # the coin under the sign
        if 0.38 < r < 0.46:
            return (150, 104, 30)
        return mix((255, 224, 120), (190, 136, 40), (x + y + 1) / 2)
    if r > 0.89 and r < 0.97:
        return EDGE

def later(x, y):
    r = math.hypot(x, y)
    if r > 0.96:
        return None
    if r > 0.86:
        return EDGE
    if r > 0.66:
        return mix((255, 220, 110), (160, 110, 30), (y + 1) / 2)
    hands = min(seg(x, y, 0, 0, 0, -0.46), seg(x, y, 0, 0, 0.34, 0.14)) - 0.095
    if hands < 0 or r > 0.59:
        return EDGE
    return mix((255, 248, 222), (214, 196, 152), (y + 1) / 2)

def render(shade):
    px = []
    for j in range(N):
        for i in range(N):
            got = [shade(((i + (si + 0.5) / SS) / N) * 2 - 1, ((j + (sj + 0.5) / SS) / N) * 2 - 1)
                   for sj in range(SS) for si in range(SS)]
            got = [c for c in got if c]
            rgb = tuple(int(sum(c[k] for c in got) / len(got)) for k in range(3)) if got else (0, 0, 0)
            px.append(rgb + (int(255 * len(got) / (SS * SS)),))
    return px

def write_tga(path, px):
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, N, N, 32, 0x28)
    with open(path, "wb") as f:
        f.write(head)
        for r, g, b, a in px:
            f.write(bytes((b, g, r, a)))

def write_png(path, images, scale=4):
    """side by side on the list's dark, large and at about the size the game shows them"""
    back, w, h = (22, 18, 14), len(images) * (N * scale + 16) + 16, N * scale + N + 32
    rows = [[back] * w for _ in range(h)]
    def put(px, ox, oy, size):
        for j in range(size):
            for i in range(size):
                r, g, b, a = px[(j * N // size) * N + i * N // size]
                rows[oy + j][ox + i] = tuple(int(c * a / 255 + d * (1 - a / 255)) for c, d in zip((r, g, b), back))
    for n, px in enumerate(images):
        put(px, 16 + n * (N * scale + 16), 8, N * scale)
        put(px, 16 + n * (N * scale + 16), N * scale + 20, 20)
    raw = b"".join(b"\0" + bytes(v for p in row for v in p) for row in rows)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))

images = []
for name, shade in (("never", never), ("later", later)):
    images.append(render(shade))
    write_tga(os.path.join(ROOT, "row-%s.tga" % name), images[-1])
    print("row-%s.tga" % name)
if len(sys.argv) > 1:
    write_png(sys.argv[1], images)
