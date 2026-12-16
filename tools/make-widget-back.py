"""Makes widget-back.tga: the widget's background, a soft stone mottle in the empty action slot's
colours (owner, 0.1.318). Tiles both ways. Run: python3 tools/make-widget-back.py"""
import math, random, struct

W, H = 256, 64
BASE = (40, 33, 23)        # the empty slot's middle tone (sampled from a screenshot)
DARK, LIGHT = (24, 18, 12), (60, 51, 38)
rng = random.Random(16001)

def lattice(n):
    return [[rng.random() for _ in range(n)] for _ in range(n)]

def smooth(t):
    return t * t * (3 - 2 * t)

def value(grid, cx, cy, x, y):
    # tileable value noise: cx x cy cells across the image
    gx, gy = x / W * cx, y / H * cy
    x0, y0 = int(gx), int(gy)
    fx, fy = smooth(gx - x0), smooth(gy - y0)
    a = grid[y0 % cy][x0 % cx]; b = grid[y0 % cy][(x0 + 1) % cx]
    c = grid[(y0 + 1) % cy][x0 % cx]; d = grid[(y0 + 1) % cy][(x0 + 1) % cx]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

octaves = [(8, 2, 0.5), (16, 4, 0.27), (32, 8, 0.15), (64, 16, 0.08)]
grids = [lattice(64) for _ in octaves]
pixels = bytearray()
for y in range(H - 1, -1, -1):            # TGA rows bottom up
    for x in range(W):
        n = sum(w * value(g, cx, cy, x, y) for g, (cx, cy, w) in zip(grids, octaves))
        n = (n - 0.5) * 1.6 + 0.5             # a little more contrast in the mottle
        n += (rng.random() - 0.5) * 0.12      # fine grain
        n = max(0.0, min(1.0, n))
        rgb = [round(d + (l - d) * n) for d, l in zip(DARK, LIGHT)]
        pixels += bytes((rgb[2], rgb[1], rgb[0], 255))
header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 8)
open("widget-back.tga", "wb").write(header + bytes(pixels))
print("widget-back.tga", W, H)
