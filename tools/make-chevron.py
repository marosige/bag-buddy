"""Draws chevron.tga (the pointed end of a ribbon step) and chevron-line.tga (the ">" between two steps),
white, to be tinted in game (32x256, no dependencies).

    python3 tools/make-chevron.py
"""
import math, os, struct

W, H, SS = 32, 256, 4
TIP = (31.0, H / 2)

def fill(x, y):
    return x <= TIP[0] * (1 - abs(y - TIP[1]) / TIP[1])

def line(x, y):
    d = 1e9
    for ax, ay, bx, by in ((0, 0) + TIP, TIP + (0, H)):
        t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
        d = min(d, math.hypot(x - ax - (bx - ax) * t, y - ay - (by - ay) * t))
    return d <= 2.2

def tga(path, inside):
    # uncompressed 32 bit, rows bottom-up (what the game reads)
    data = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 8))
    for j in reversed(range(H)):
        for i in range(W):
            n = sum(inside(i + (si + 0.5) / SS, j + (sj + 0.5) / SS) for si in range(SS) for sj in range(SS))
            data += bytes((255, 255, 255, 255 * n // (SS * SS)))
    open(path, "wb").write(data)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
tga(os.path.join(ROOT, "chevron.tga"), fill)
tga(os.path.join(ROOT, "chevron-line.tga"), line)
