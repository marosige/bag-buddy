"""Draws anvil.tga, the mark on craft materials (32x32, no dependencies). The other marks are the game's.

    python3 tools/make-gavel.py [preview.png]
"""
import math, os, struct, sys, zlib

SIZE, SS = 32, 6
OUTLINE, DARK = 2.0, (28, 16, 8)

# the anvil: the mark on craft materials
ANVIL = [(2, 8), (10, 8), (28, 8), (28, 14), (21, 15), (20, 20), (26, 24), (26, 28), (8, 28), (8, 24),
         (14, 20), (13, 15), (8, 14)]

def polygon(points, x, y):
    d, inside = 1e9, False
    for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
        t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
        d = min(d, math.hypot(x - ax - (bx - ax) * t, y - ay - (by - ay) * t))
        if (ay > y) != (by > y) and x < ax + (bx - ax) * (y - ay) / (by - ay):
            inside = not inside
    return -d if inside else d

def anvil(x, y):
    d = polygon(ANVIL, x, y)
    light = max(0.0, min(1.0, 1.1 - (y - 7) / 18))
    if d <= 0: return tuple(int(a + (b - a) * light) for a, b in zip((86, 100, 124), (228, 238, 255))) + (255,)
    if d <= OUTLINE: return DARK + (255,)
    return (0, 0, 0, 0)

def render(sample):
    rows = []
    for j in range(SIZE):
        row = []
        for i in range(SIZE):
            acc = [0, 0, 0, 0]
            for sj in range(SS):
                for si in range(SS):
                    r, g, b, a = sample(i + (si + 0.5) / SS, j + (sj + 0.5) / SS)
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            a = acc[3]
            row.append(tuple(acc[k] // a if a else 0 for k in range(3)) + (a // (SS * SS),))
        rows.append(row)
    return rows

def tga(path, rows):
    # uncompressed 32 bit, rows bottom-up (what the game reads)
    data = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 8))
    for row in reversed(rows):
        for r, g, b, a in row:
            data += bytes((b, g, r, a))
    open(path, "wb").write(data)

def png(path, rows, scale=8):
    raw = bytearray()
    for row in rows:
        line = bytearray()
        for r, g, b, a in row:
            bg = 60
            line += bytes((*(int((c * a + bg * (255 - a)) / 255) for c in (r, g, b)),)) * scale
        for _ in range(scale):
            raw += b"\0" + line
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    w = SIZE * scale
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, w, 8, 2, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b""))

rows = render(anvil)
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
tga(os.path.join(ROOT, "anvil.tga"), rows)
if len(sys.argv) > 1:
    png(sys.argv[1], rows)
