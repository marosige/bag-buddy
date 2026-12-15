"""Draws craft.tga, the mark on craft materials, and gavel.tga, the mark on auction items (32x32, no
dependencies). The other marks are the game's.

    python3 tools/make-gavel.py [preview.png]
"""
import math, os, struct, sys, zlib

SIZE, SS = 32, 6
OUTLINE, DARK = 2.0, (28, 16, 8)

def polygon(points, x, y):
    d, inside = 1e9, False
    for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
        t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
        d = min(d, math.hypot(x - ax - (bx - ax) * t, y - ay - (by - ay) * t))
        if (ay > y) != (by > y) and x < ax + (bx - ax) * (y - ay) / (by - ay):
            inside = not inside
    return -d if inside else d

# the cog: the mark on craft materials, one for every profession (steel with a gold hub, a dark rim)
TEETH, OUTER, INNER = 8, 13.8, 10.2
COG = [(16 + r * math.cos(a), 16 + r * math.sin(a))
       for k in range(TEETH) for a0 in [2 * math.pi * k / TEETH]
       for a, r in ((a0 - 0.27, INNER), (a0 - 0.17, OUTER), (a0 + 0.17, OUTER), (a0 + 0.27, INNER))]

def cog(x, y):
    far = math.hypot(x - 16, y - 16)
    d = max(polygon(COG, x, y), 3.2 - far)   # the hole in the middle
    light = max(0.0, min(1.0, 1.0 - ((x - 3) + (y - 3)) / 36))
    def mix2(dark, bright): return tuple(int(a + (b - a) * light) for a, b in zip(dark, bright))
    if d > 0:
        return (30, 17, 6, 255) if d <= 1.7 else (0, 0, 0, 0)
    if far < 6.4: return mix2((150, 98, 18), (255, 232, 130)) + (255,)
    if far < 7.5: return (30, 17, 6, 255)
    return mix2((86, 100, 124), (232, 240, 255)) + (255,)

# the gavel: the mark on auction items (banded wood with gold ends, a dark rim)
RIM = (30, 17, 6)
def mix(a, b, t): t = max(0, min(1, t)); return tuple(int(x + (y - x) * t) for x, y in zip(a, b))
def rbox(x, y, cx, cy, ang, hl, hw, r=1.0):
    c, s = math.cos(ang), math.sin(ang)
    u, v = (x - cx) * c + (y - cy) * s, -(x - cx) * s + (y - cy) * c
    qx, qy = abs(u) - hl + r, abs(v) - hw + r
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r, u, v
def cyl(v, hw, dark, light):   # a lit cylinder: brightest a third from the upper side
    return mix(light, dark, abs(v / hw + 0.35) * 0.9)
WOOD = ((105, 58, 22), (232, 178, 104)); GOLD = ((150, 98, 18), (255, 232, 130))
def gavel(hx, hy, hl, hw, ex, ey, hand):
    """head centre, half length, half width, handle end, handle half width"""
    ha = math.atan2(ey - hy, ex - hx); across = ha - math.pi / 2
    def parts(x, y):
        out = []
        L = math.hypot(ex - hx, ey - hy)
        d, u, v = rbox(x, y, (hx + ex) / 2, (hy + ey) / 2, ha, L / 2, hand, hand)
        out.append((d, cyl(v, hand, *WOOD)))
        d, u, v = rbox(x, y, ex - math.cos(ha) * 1.5, ey - math.sin(ha) * 1.5, ha, 2.2, hand + 0.6, 1.2)
        out.append((d, cyl(v, hand + 0.6, *GOLD)))
        d, u, v = rbox(x, y, hx, hy, across, hl, hw, 2.0)
        # the head's long axis: shade across it (v)
        col = cyl(v, hw, *WOOD)
        if abs(u) > hl * 0.7: col = cyl(v, hw, *GOLD)
        out.append((d, col))
        return out
    return parts
def block(cx, cy, hl, hh):
    def parts(x, y):
        d, u, v = rbox(x, y, cx, cy, 0, hl, hh, 1.2)
        col = cyl(v, hh, *WOOD)
        if v < -hh + 1.6: col = GOLD[1]
        return [(d, col)]
    return parts
def layered(layers, x, y, rim=1.7):
    col = None
    for d, c in (part for layer in layers for part in layer(x, y)):
        if d <= 0: col = c
        elif d <= rim: col = RIM
    return col + (255,) if col else (0, 0, 0, 0)

# the auction house behind the mallet (owner): a plain grey house with two darker columns, so the
# mallet stands out from any item picture
def box(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]

HOUSE = [(2, 11), (16, 2), (30, 11), (28, 11), (28, 27), (30, 27), (30, 30), (2, 30), (2, 27), (4, 27), (4, 11)]
ROOF = [(2, 11), (16, 2), (30, 11)]
COLUMNS = (box(5.5, 12.5, 9.5, 26.5), box(22.5, 12.5, 26.5, 26.5))

def house(x, y):
    d = polygon(HOUSE, x, y)
    if d > 0:
        return (30, 17, 6, 255) if d <= 1.6 else (0, 0, 0, 0)
    if polygon(ROOF, x, y) <= 0 or y >= 27:
        return (196, 192, 182, 255)                      # roof and step
    if any(polygon(c, x, y) <= 0 for c in COLUMNS):
        return (84, 80, 74, 255)
    return (138, 133, 123, 255)

def mallet(x, y):
    front = layered([gavel(14.2, 17.6, 5.6, 3.0, 21.6, 25, 1.4)], x, y, 1.3)
    return front if front[3] else house(x, y)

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

rows = render(cog)
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
tga(os.path.join(ROOT, "craft.tga"), rows)
tga(os.path.join(ROOT, "gavel.tga"), render(mallet))
if len(sys.argv) > 1:
    png(sys.argv[1], rows)
