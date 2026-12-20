#!/usr/bin/env python3
"""Draws the four small signs of the filters' fits (mine, above, below, not for me) as 64x64 TGAs in the addon folder.

Round, a dark bronze rim with a light on its top edge, a coloured gem-like inside (the colours of the owner's other addon: yellow, green, orange, red), a cream glyph with a dark edge:
the game's own badge mood, all four of one make. Pure Python (no Pillow): `python3 tools/make-fit-signs.py`.
A new or changed texture needs a full game restart.
"""
import math, os, struct

N, SS = 64, 4
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

def seg(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)

def chevron(up):
    s = -1 if up else 1
    def sdf(x, y):
        # two strokes meeting at the tip (a little above or below the middle)
        tip = -0.2 * s * -1 if False else 0.0
        a = seg(x, y, -0.42, -0.14 * s, 0.0, 0.2 * s)
        b = seg(x, y, 0.42, -0.14 * s, 0.0, 0.2 * s)
        return min(a, b) - 0.13
    return sdf

def gem(x, y):
    return (abs(x) + abs(y)) * 0.7071 - 0.30   # a diamond

def nope(x, y):
    ring = abs(math.hypot(x, y) - 0.46) - 0.085
    bar = seg(x, y, -0.33, 0.33, 0.33, -0.33) - 0.085
    return min(ring, bar)

def everything(x, y):
    # a ring with a dot in it: all of them
    ring = abs(math.hypot(x, y) - 0.42) - 0.085
    return min(ring, math.hypot(x, y) - 0.17)

SIGNS = {
    "all": ((110, 140, 190), everything),
    # (the quest log's own colours for how a level stands to yours: yellow = yours, green = easier, orange = harder)
    "mine": ((237, 215, 53), gem),
    "above": ((228, 127, 38), chevron(True)),
    "below": ((69, 184, 64), chevron(False)),
    "other": ((197, 52, 39), nope),
}

def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))

def shade(color, glyph, x, y):
    """the colour and alpha at one sample: (r, g, b, a)"""
    r = math.hypot(x, y)
    if r > 0.96:
        return (0, 0, 0, 0)
    if r > 0.80:
        rim = mix((150, 112, 58), (46, 30, 14), min(1, max(0, (y + 1) / 2)))
        if y < -0.45 and r > 0.84:
            rim = mix(rim, (240, 212, 140), 0.5)   # the light on the top edge
        return rim + (255,)
    inside = mix(tuple(min(255, c * 1.25) for c in color), tuple(c * 0.62 for c in color), min(1, max(0, (y + 0.8) / 1.6)))
    d = glyph(x, y)
    if d < 0:
        return (255, 244, 206, 255)
    if d < 0.07:
        return mix(inside, (30, 20, 10), 0.8) + (255,)
    return inside + (255,)

def render(color, glyph):
    px = []
    for j in range(N):
        for i in range(N):
            acc = [0.0, 0.0, 0.0, 0.0]
            for sj in range(SS):
                for si in range(SS):
                    x = ((i + (si + 0.5) / SS) / N) * 2 - 1
                    y = ((j + (sj + 0.5) / SS) / N) * 2 - 1
                    r, g, b, a = shade(color, glyph, x, y)
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            a = acc[3] / (SS * SS)
            if acc[3] > 0:
                px.append((int(acc[0] / acc[3]), int(acc[1] / acc[3]), int(acc[2] / acc[3]), int(a)))
            else:
                px.append((0, 0, 0, 0))
    return px

def write_tga(path, px):
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, N, N, 32, 0x28)   # top-left origin, 8 alpha bits
    with open(path, "wb") as f:
        f.write(head)
        for r, g, b, a in px:
            f.write(bytes((b, g, r, a)))

for key, (color, glyph) in SIGNS.items():
    write_tga(os.path.join(ROOT, "fit-%s.tga" % key), render(color, glyph))
    print("fit-%s.tga" % key)
