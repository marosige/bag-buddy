"""Draws gavel.tga (the mark on items to sell at the auction house) anvil.tga (craft materials) and delete.tga (throw away) (32x32, no dependencies).

    python3 tools/make-gavel.py [preview.png]
"""
import math, os, struct, sys, zlib

SIZE, SS = 32, 6
OUTLINE, DARK = 2.0, (28, 16, 8)
R = math.sqrt(0.5)

def head(x, y):
    """the hammer head: a rounded bar from bottom left to top right; (distance, colour)"""
    dx, dy = x - 12, y - 12
    u, v = (dx - dy) * R, (dx + dy) * R            # along the head, across it
    qx, qy = abs(u) - (10 - 2), abs(v) - (5.2 - 2)
    d = math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - 2
    light = max(0.0, min(1.0, 0.5 - v / 9))        # lit from the top left
    steel = tuple(int(a + (b - a) * light) for a, b in zip((112, 118, 132), (245, 248, 255)))
    band = 5.2 < abs(u) < 7.2
    gold = tuple(int(a + (b - a) * light) for a, b in zip((150, 96, 20), (255, 222, 110)))
    return d, gold if band else steel

def handle(x, y):
    ax, ay, bx, by = 14, 14, 27, 27
    t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
    px, py = x - (ax + (bx - ax) * t), y - (ay + (by - ay) * t)
    d = math.hypot(px, py) - 2.4
    light = max(0.0, min(1.0, 0.5 + (px - py) / 5))
    return d, tuple(int(a + (b - a) * light) for a, b in zip((104, 56, 20), (214, 146, 72)))

def sample(x, y):
    hd, hc = head(x, y)
    if hd <= 0: return hc + (255,)
    if hd <= OUTLINE: return DARK + (255,)
    d, c = handle(x, y)
    if d <= 0: return c + (255,)
    if d <= OUTLINE: return DARK + (255,)
    return (0, 0, 0, 0)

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

# the big red cross: throw this away
def cross(x, y):
    d = 1e9
    for ax, ay, bx, by in ((7, 7, 25, 25), (25, 7, 7, 25)):
        t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
        d = min(d, math.hypot(x - ax - (bx - ax) * t, y - ay - (by - ay) * t) - 4.2)
    light = max(0.0, min(1.0, 1.2 - y / 26))
    if d <= 0: return tuple(int(a + (b - a) * light) for a, b in zip((190, 0, 0), (255, 84, 60))) + (255,)
    if d <= 1.2: return (255, 255, 255, 255)          # a white rim, then dark: reads on any icon
    if d <= 2.8: return DARK + (255,)
    return (0, 0, 0, 0)

def render(sample=sample):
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

rows = render()
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
tga(os.path.join(ROOT, "gavel.tga"), rows)
tga(os.path.join(ROOT, "anvil.tga"), render(anvil))
tga(os.path.join(ROOT, "delete.tga"), render(cross))
if len(sys.argv) > 1:
    png(sys.argv[1], render(cross))
