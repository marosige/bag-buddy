"""Bank Buddy's chest, a small 3D model rendered from the angle of the game's own bank picture (owner, 2026-12-22):
seen from the front left and from above, a wooden chest with steel bands, its vaulted lid closing over a heap of gold,
the buddy's eyes and eyebrows floating in front of the lid, turned to whoever looks.

    python3 tools/make-bank-chest.py [--quick]
    python3 tools/make-textures.py --no-render      (then the bar's texture out of the bar's picture)

Needs Pillow and numpy. Writes icon/BankBuddy_chest_512.png (clear around the chest), bankbuddy.tga (the same at
128x128, graded like the other textures) and icon/BankBuddy_bar_512.png (the chest on a dark ground with the gold's
glow behind it, for the bag bar). --quick renders at a quarter of the pixels, to try a change.

The model, in its own units: x along the chest, y up, z towards the front. The body and the lid are distance fields
(boxes and a vault, bands, rivets) walked ray by ray; the coins are discs, each cut by the rays it covers. The lid is
the closed lid turned round its hinge at the back by OPEN degrees.
"""
import importlib.util
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ICON = os.path.join(ROOT, "icon")
QUICK = "--quick" in sys.argv
np.seterr(all="ignore")                 # (macOS' Accelerate warns about every matrix product)
N = 512 if QUICK else 1536              # rendered size, brought down to 512

# the chest
LONG, DEEP, HIGH = 1.0, 0.66, 0.80      # half length, half depth, the body's height
WALL, SKIRT = 0.08, 0.13                # the boards' thickness, the straight part under the vault
OPEN = np.radians(25)                   # how far the lid still stands open
BAND = 0.035                            # how far the steel stands out of the wood
BANDS = (-0.80, 0.0, 0.80)              # the lid's three bands
# the camera
TURN, RISE, FAR, ZOOM = np.radians(-29), np.radians(33), 5.0, 1.50
LOOK = np.array([-0.02, 0.775, -0.06])

# the face (owner: "the eyes float in front of the chest, not go up its round like a sticker"): flat to the viewer, in its
# own measures: across, up and towards the viewer from the middle between the eyes
FACE_UP, FACE_OUT = 0.27, 0.22          # the place on the vault it floats over, and how far in front of it
EYES = (-0.265, 0.265)
EYE_W, EYE_H, EYE_DEEP = 0.190, 0.232, 0.075
BROW_UP, BROW_W, BROW_R = 0.330, 0.200, 0.050

WOOD, STEEL, GOLD, DARK, COIN, EYEBALL, BROW = 1, 2, 3, 4, 5, 6, 7


def unit(v):
    v = np.asarray(v, dtype=np.float32)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


BACK = unit([np.sin(TURN) * np.cos(RISE), np.sin(RISE), np.cos(TURN) * np.cos(RISE)])      # from the chest to the eye
EYE = (LOOK + BACK * FAR).astype(np.float32)
SIDE = unit(np.cross([0, 1, 0], BACK))
UP = np.cross(BACK, SIDE).astype(np.float32)

# the face hangs over the front of the vault, level with the lid's own slant in the picture
_a, _r = FACE_UP / DEEP, DEEP
_y, _z = SKIRT + _r * np.sin(_a), _r * np.cos(_a) + DEEP
FACE = np.array([0.0, HIGH + np.cos(OPEN) * _y + np.sin(OPEN) * _z, -DEEP - np.sin(OPEN) * _y + np.cos(OPEN) * _z]) + BACK * FACE_OUT
FACE = FACE.astype(np.float32)
FACE_SIDE = unit(np.array([1.0, 0, 0]) - BACK * BACK[0]).astype(np.float32)
FACE_TOP = np.cross(BACK, FACE_SIDE).astype(np.float32)


# ---- noise (value noise on a hashed grid) ----

def _hash(ix, iy, iz):
    h = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + iz.astype(np.int64) * 2147483647) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFF).astype(np.float32) / 65535.0


def noise(p):
    i = np.floor(p).astype(np.int64)
    f = (p - i).astype(np.float32)
    f = f * f * (3 - 2 * f)
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[:, 0] if dx else 1 - f[:, 0]) * (f[:, 1] if dy else 1 - f[:, 1]) * (f[:, 2] if dz else 1 - f[:, 2])
                out = out + w * _hash(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz)
    return out


def fbm(p, octaves=4):
    out, size = 0, 0.5
    for _ in range(octaves):
        out = out + size * noise(p)
        p, size = p * 2.03 + 17.1, size * 0.5
    return out


# ---- distance fields ----

def meet(*ds, r=0.0):
    """the common part of several shapes, its edges rounded by r"""
    d = np.stack(ds) + r
    return np.linalg.norm(np.maximum(d, 0), axis=0) + np.minimum(d.max(axis=0), 0) - r


def box(x, y, z, c, h, r=0.0):
    return meet(np.abs(x - c[0]) - h[0], np.abs(y - c[1]) - h[1], np.abs(z - c[2]) - h[2], r=r)


def to_lid(p):
    """a point in the closed lid's own place (y 0 = the lid's lower edge)"""
    c, s = np.cos(OPEN), np.sin(OPEN)
    y, z = p[:, 1] - HIGH, p[:, 2] + DEEP
    return np.stack([p[:, 0], c * y - s * z, s * y + c * z - DEEP], axis=1)


def vault(y, z, grow=0.0):
    """the lid's section: a half round on a straight skirt, open below"""
    up = y - SKIRT
    return np.where(up > 0, np.hypot(z, np.maximum(up, 0)), np.abs(z)) - DEEP - grow


def rivets():
    out = []
    for x in BANDS:                                         # (angle on the vault from the front, in degrees)
        for a in (14, 64, 112):
            a = np.radians(a)
            out.append((x, SKIRT + (DEEP + BAND) * np.sin(a), (DEEP + BAND) * np.cos(a)))
    return out


LID_RIVETS = rivets()
BODY_RIVETS = [(x, y, DEEP + BAND) for x in (-0.90, 0.90) for y in (0.10, 0.42)] + \
              [(-LONG - BAND, y, z) for z in (-0.55, 0.55) for y in (0.10, 0.42)] + \
              [(x, HIGH - 0.075, DEEP + BAND) for x in (-0.90, -0.45, 0.45, 0.90)] + \
              [(-LONG - BAND, HIGH - 0.075, z) for z in (-0.55, 0.0, 0.55)]


def balls(x, y, z, places, r):
    d = np.full(x.shape, 9.0, dtype=np.float32)
    for cx, cy, cz in places:
        d = np.minimum(d, np.sqrt((x - cx) ** 2 + (y - cy) ** 2 + (z - cz) ** 2) - r)
    return d


def heap_height(x, z):
    """the gold's surface: a mound, higher in the middle and towards the back, up to the rim in front"""
    return HIGH - 0.03 + 0.20 * np.exp(-((x - 0.15) / 0.62) ** 2 - ((z + 0.05) / 0.42) ** 2)


def parts(p):
    """every part's distance: (distance, material, belongs to the lid)"""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ax, az = np.abs(x), np.abs(z)
    inside = np.maximum(np.maximum(ax - LONG + WALL, az - DEEP + WALL), WALL - y)
    body = np.maximum(box(x, y, z, (0, HIGH / 2, 0), (LONG, HIGH / 2, DEEP), 0.02), -inside)
    fat = meet(ax - LONG - BAND, az - DEEP - BAND, np.abs(y - HIGH / 2) - HIGH / 2 - 0.02, r=0.02)
    hollow = -np.maximum(ax - LONG + WALL + 0.02, az - DEEP + WALL + 0.02)
    rim = np.maximum(meet(fat, np.abs(y - HIGH + 0.06) - 0.085, r=0.015), hollow)
    foot = meet(fat, y - 0.09, r=0.015)
    corner = meet(fat, 0.80 - ax, 0.44 - az, r=0.015)
    middle = meet(fat, ax - 0.13, -z, r=0.015)
    lock = box(x, y, z, (0, HIGH - 0.13, DEEP + 0.05), (0.19, 0.21, 0.05), 0.03)
    hole = np.minimum(np.hypot(x, y - HIGH + 0.10) - 0.055, np.maximum(ax - 0.028, np.abs(y - HIGH + 0.18) - 0.09))
    hole = np.maximum(hole, np.abs(z - DEEP - 0.10) - 0.012)
    mound = np.maximum.reduce([(y - heap_height(x, z)) * 0.8, ax - LONG + WALL, az - DEEP + WALL, WALL - y])

    q = to_lid(p)
    lx, ly, lz = q[:, 0], q[:, 1], q[:, 2]
    alx = np.abs(lx)
    out = vault(ly, lz)
    shell = meet(out, alx - LONG, -ly, r=0.02)
    empty = np.maximum(np.maximum(vault(ly, lz, -WALL), alx - LONG + WALL), -ly - 1)
    shell = np.maximum(shell, -empty)
    fat_lid = vault(ly, lz, BAND)
    straps = np.minimum.reduce([np.abs(lx - b) - 0.115 for b in BANDS])
    strap = np.maximum(meet(fat_lid, straps, -ly - 0.01, r=0.015), -empty)
    lip = np.maximum(meet(fat_lid, alx - LONG - BAND, np.abs(ly - 0.075) - 0.095, r=0.02), -empty)
    ball, brow = face_parts(p)
    return [(body, WOOD, 0), (rim, STEEL, 0), (foot, STEEL, 0), (corner, STEEL, 0), (middle, STEEL, 0), (lock, STEEL, 0),
            (balls(x, y, z, BODY_RIVETS, 0.034), STEEL, 0), (hole, DARK, 0), (mound, GOLD, 0),
            (shell, WOOD, 1), (strap, STEEL, 1), (lip, STEEL, 1), (balls(lx, ly, lz, LID_RIVETS, 0.042), STEEL, 1),
            (ball, EYEBALL, 0), (brow, BROW, 0)]


def to_face(p):
    """a point in the face's own place: across, up, towards the viewer"""
    d = p - FACE
    return d @ FACE_SIDE, d @ FACE_TOP, d @ BACK


def brow_line(u):
    """how high a brow runs: a raised, friendly arch"""
    w = u / BROW_W
    return BROW_UP - 0.075 * w * w


def face_parts(p):
    x, up, out = to_face(p)
    ball = brow = np.full(x.shape, 9.0, dtype=np.float32)
    for cx in EYES:
        u = x - cx
        k = np.sqrt((u / EYE_W) ** 2 + (up / EYE_H) ** 2 + (out / EYE_DEEP) ** 2)
        g = np.sqrt((u / EYE_W ** 2) ** 2 + (up / EYE_H ** 2) ** 2 + (out / EYE_DEEP ** 2) ** 2)
        ball = np.minimum(ball, k * (k - 1) / np.maximum(g, 1e-4))
        near = np.clip(u, -BROW_W, BROW_W)
        thick = BROW_R * (1.10 - 0.45 * (near / BROW_W) ** 2)
        brow = np.minimum(brow, np.sqrt((u - near) ** 2 + (up - brow_line(near)) ** 2 + out ** 2) - thick)
    return ball * 0.8, brow * 0.8


def field(p):
    return np.minimum.reduce([d for d, _, _ in parts(p)]).astype(np.float32)


def normal(p, e=0.0015):
    n = np.zeros_like(p)
    for k in np.array([[1, -1, -1], [-1, -1, 1], [-1, 1, -1], [1, 1, 1]], dtype=np.float32):
        n += k * field(p + k * e)[:, None]
    return unit(n)


# ---- the camera ----

def rays():
    s = (np.arange(N, dtype=np.float32) + 0.5) / N * 2 - 1
    u, v = np.meshgrid(s, -s)
    return unit(SIDE * (u * ZOOM)[..., None] + UP * (v * ZOOM)[..., None] - BACK * FAR).reshape(-1, 3)


def screen(p):
    """a point's place in the picture, in pixels"""
    d = np.asarray(p, dtype=np.float32) - EYE
    w = -(d @ BACK)
    return ((d @ SIDE) / w * FAR / ZOOM + 1) * N / 2, (1 - (d @ UP) / w * FAR / ZOOM) * N / 2


def march(o, d, far=9.0, steps=110):
    t = np.full(len(d), 2.6 if o.ndim == 1 else 0.02, dtype=np.float32)
    live = np.arange(len(d))
    hit = np.zeros(len(d), dtype=bool)
    for _ in range(steps):
        p = (o if o.ndim == 1 else o[live]) + d[live] * t[live, None]
        dist = field(p)
        near = dist < 0.0008
        hit[live[near]] = True
        t[live] += np.where(near, 0, dist * 0.9)
        live = live[~near & (t[live] < far)]
        if not len(live):
            break
    return t, hit


def shadow(p, light, reach=2.4):
    """how much of the light arrives, soft at the edge"""
    out = np.ones(len(p), dtype=np.float32)
    t = np.full(len(p), 0.03, dtype=np.float32)
    live = np.arange(len(p))
    for _ in range(36):
        dist = field(p[live] + light * t[live, None])
        out[live] = np.minimum(out[live], np.clip(9 * dist / t[live], 0, 1))
        t[live] += np.clip(dist, 0.02, 0.2)
        live = live[(out[live] > 0.01) & (t[live] < reach)]
        if not len(live):
            break
    return out


def corners(p, n):
    """the shade in the corners (0 dark .. 1 open)"""
    shade = np.zeros(len(p), dtype=np.float32)
    for i, h in enumerate((0.03, 0.08, 0.16, 0.30)):
        shade += (h - field(p + n * h)) / h * (0.38, 0.28, 0.2, 0.14)[i]
    return np.clip(1 - shade, 0, 1)


# ---- the coins ----

def coins(d, t, ident):
    """discs lying on the heap, each only looked at in the pixels it can cover"""
    rng = np.random.default_rng(7)
    n = np.zeros((N * N, 3), dtype=np.float32)
    tone = np.zeros(N * N, dtype=np.float32)
    ring = np.zeros(N * N, dtype=np.float32)
    count = 0
    for i in range(260):
        x, z = rng.uniform(-LONG + 0.17, LONG - 0.17), rng.uniform(-DEEP + 0.16, DEEP - 0.13)
        e = 0.02
        slope = np.array([heap_height(x + e, z) - heap_height(x - e, z), heap_height(x, z + e) - heap_height(x, z - e)]) / (2 * e)
        axis = unit(np.array([-slope[0] + rng.normal(0, 0.20), 1.0, -slope[1] + rng.normal(0.14, 0.20)]))
        c = np.array([x, heap_height(x, z) + rng.uniform(-0.005, 0.045), z], dtype=np.float32)
        r, h = rng.uniform(0.125, 0.150), 0.020
        sx, sy = screen(c)
        reach = int(r * N / ZOOM / 2 * 1.35) + 2
        x0, x1 = max(int(sx) - reach, 0), min(int(sx) + reach, N)
        y0, y1 = max(int(sy) - reach, 0), min(int(sy) + reach, N)
        idx = (np.arange(y0, y1)[:, None] * N + np.arange(x0, x1)).ravel()
        dd = d[idx]
        oc = EYE - c
        da, oa = dd @ axis, oc @ axis
        # the face towards the eye
        side = np.sign(oa)
        tf = (side * h - oa) / da
        pf = oc + dd * tf[:, None]
        rad = np.sqrt(np.maximum((pf * pf).sum(1) - h * h, 0))
        face = rad < r
        # the milled edge
        dp, op = dd - da[:, None] * axis, oc - oa * axis
        a, b, cc = (dp * dp).sum(1), (dp @ op), op @ op - r * r
        disc = b * b - a * cc
        te = (-b - np.sqrt(np.maximum(disc, 0))) / a
        edge = (disc > 0) & (np.abs(oa + da * te) < h)
        tt = np.where(face, tf, np.where(edge, te, 99.0))
        win = tt < t[idx]
        w = idx[win]
        t[w] = tt[win]
        ident[w] = 100 + i
        nn = np.where(face[:, None], axis * side, unit(op + dp * te[:, None] + 1e-6))
        # a raised border and a worn middle
        groove = np.exp(-((rad / r - 0.80) / 0.07) ** 2) * face
        nn = unit(nn - (pf / np.maximum(rad, 1e-4)[:, None]) * (groove * 0.7)[:, None])
        n[w] = nn[win]
        tone[w] = rng.uniform(0.80, 1.12)
        ring[w] = groove[win]
        count += 1
    return n, tone, ring


# ---- the face's colours ----

def ellipse(u, v, a, b):
    """a signed distance to an ellipse, near enough at its edge"""
    k = np.hypot(u / a, v / b)
    g = np.hypot(u / (a * a), v / (b * b)) / np.maximum(k, 1e-5)
    return (k - 1) / np.maximum(g, 1e-5)


def over(rgb, colour, amount):
    return rgb * (1 - amount[:, None]) + np.asarray(colour, dtype=np.float32) * amount[:, None]


def eye_colour(p, light):
    """the backpack's eyes: cream, a dark line round them, brown pupils with a light in them"""
    x, up, _ = to_face(p)
    soft = 0.006
    line = np.array([0.045, 0.028, 0.022])

    def fill(dist):
        return np.clip(0.5 - dist / soft, 0, 1)
    u = x - np.where(x < 0, EYES[0], EYES[1])
    white = np.array([0.98, 0.93, 0.80]) * np.clip(0.60 + 0.42 * light + 0.10 * (up / EYE_H), 0, 1.02)[:, None]
    white = over(white, line, fill(-(ellipse(u, up, EYE_W, EYE_H) + 0.020)))
    pu, pv = u - 0.036, up + 0.050                          # both look down at the gold and a little to the right
    white = over(white, line, fill(ellipse(pu, pv, 0.116, 0.136)))
    ring = fill(ellipse(pu, pv, 0.095, 0.114))[:, None]
    white = white * (1 - ring) + np.array([0.42, 0.22, 0.09]) * np.clip(0.60 - pv / 0.2, 0.2, 1)[:, None] * ring
    white = over(white, line, fill(ellipse(pu, pv, 0.060, 0.073)))
    return over(white, (1, 1, 0.97), fill(ellipse(pu + 0.040, pv - 0.054, 0.038, 0.045)))


# ---- the picture ----

KEY = unit([-0.42, 0.95, 0.72])                             # the light, from above on the left
RIM = unit([0.85, 0.35, -0.62])                             # the gold's glow behind


def render():
    d = rays()
    t, hit = march(EYE, d)
    t[~hit] = 99.0
    ident = np.zeros(N * N, dtype=np.int32)
    material = np.zeros(N * N, dtype=np.int8)
    is_lid = np.zeros(N * N, dtype=bool)
    h = np.flatnonzero(hit)
    p = EYE + d[h] * t[h, None]
    every = parts(p)
    first = np.argmin(np.stack([q[0] for q in every]), axis=0)
    material[h] = np.array([q[1] for q in every])[first]
    is_lid[h] = np.array([q[2] for q in every])[first] == 1
    ident[h] = first + 1
    n = np.zeros((N * N, 3), dtype=np.float32)
    n[h] = normal(p)
    coin_n, tone, ring = coins(d, t, ident)
    c = ident >= 100
    material[c], is_lid[c], n[c] = COIN, False, coin_n[c]

    h = np.flatnonzero(ident > 0)
    p, nn, m, view = EYE + d[h] * t[h, None], n[h], material[h], -d[h]
    lid = is_lid[h]
    q = np.where(lid[:, None], to_lid(p), p)
    x, y, z = q[:, 0], q[:, 1], q[:, 2]
    along = np.arctan2(np.maximum(y - SKIRT, 0), z) * DEEP + np.minimum(y - SKIRT, 0)       # up the vault

    # the wood: boards along the chest, grain, dark gaps between them
    end = np.abs(nn[:, 0]) > 0.7
    row = np.where(lid & ~end, along, y)
    long = np.where(end, z, x)
    board = row / 0.215 + 0.12
    gap = np.abs(board - np.round(board)) * 0.215
    which = np.floor(board + 0.5)
    grain = fbm(np.stack([long * 3.2 + which * 7.7, row * 30, which * 3.1 + end * 9], axis=1), 4)
    blotch = fbm(np.stack([x * 3, y * 3 + which, z * 3], axis=1), 3)
    wood = np.array([0.36, 0.225, 0.115]) * (0.45 + 0.80 * grain + 0.45 * blotch)[:, None] * \
        (0.88 + 0.24 * _hash(which, which * 0 + 3, end * 1))[:, None]
    crack = np.clip(1 - gap / 0.017, 0, 1)
    wood = wood * (1 - 0.88 * crack)[:, None]
    wood = wood * (1 + 0.45 * np.clip(1 - np.abs(gap - 0.028) / 0.013, 0, 1))[:, None]      # the light on a board's edge
    # the steel: blue-grey, worn, scratched
    worn = fbm(q * 7.0, 4)
    fine = fbm(q * np.array([42, 42, 42]), 2)
    steel = np.array([0.235, 0.265, 0.32]) * (0.52 + 0.75 * worn + 0.35 * fine)[:, None]
    gold = np.array([1.0, 0.66, 0.13])
    base = np.zeros((len(h), 3), dtype=np.float32)
    base[m == WOOD] = wood[m == WOOD]
    base[m == STEEL] = steel[m == STEEL]
    base[m == GOLD] = gold * 0.30
    base[m == DARK] = (0.012, 0.010, 0.012)
    cm = m == COIN
    base[cm] = gold * tone[h][cm, None]
    base[cm] *= (1 - 0.30 * ring[h][cm])[:, None]

    hair = m == BROW
    base[hair] = np.array([0.115, 0.052, 0.022]) * (0.45 + 1.10 * noise(np.stack([(p @ FACE_SIDE) * 70, (p @ FACE_TOP) * 16, z * 0], axis=1)))[hair, None]
    bump = np.stack([fbm(q * 16 + 3, 3), fbm(q * 16 + 31, 3), fbm(q * 16 + 67, 3)], axis=1) - 0.44
    nn = unit(nn + bump * np.where(m == STEEL, 0.35, np.where(m == WOOD, 0.22, np.where(m == EYEBALL, 0, 0.05)))[:, None])

    shade = corners(p, nn)
    light = shadow(p + nn * 0.01, KEY)
    light = np.where(cm, 0.34 + 0.66 * light, light)        # the gold keeps its own light under the lid
    diffuse = np.clip(nn @ KEY, 0, 1) * light
    half = unit(KEY + view)
    shine = np.clip((nn * half).sum(1), 0, 1)
    rgb = base * (diffuse[:, None] * np.array([1.75, 1.62, 1.42]))
    sky = 0.5 + 0.5 * nn[:, 1]
    rgb += base * (shade * (0.20 + 0.30 * sky))[:, None] * np.array([0.86, 0.95, 1.18])
    rgb += np.where(m == STEEL, 0.40, 0)[:, None] * (shine ** 18 * light)[:, None] * np.array([1.0, 0.98, 0.95])
    rgb += np.where(cm, 1.0, 0)[:, None] * (shine ** 26 * light)[:, None] * np.array([1.0, 0.92, 0.62])
    # worn, light edges, as the game paints its steel and wood
    e = 0.028
    edge = np.clip((field(p - nn * e) + e) / e - 0.10, 0, 1)
    rgb += np.where(m == STEEL, 0.34, np.where(m == WOOD, 0.10, 0))[:, None] * (edge * (0.25 + 0.75 * sky) * (0.4 + 0.9 * worn))[:, None] * \
        np.array([0.90, 0.96, 1.08])
    # the gold's glow: on what looks at the opening, strongest near it
    source = np.array([0.1, HIGH + 0.10, 0.12])
    to = source - p
    dist = np.linalg.norm(to, axis=1)
    glow = np.clip((nn * (to / dist[:, None])).sum(1) * 0.8 + 0.2, 0, 1) / (0.25 + dist * dist * 2.2)
    rgb += np.where(cm, 0.10, np.where(m == DARK, 0, 0.42))[:, None] * glow[:, None] * np.array([1.0, 0.60, 0.12]) * (0.35 + base)
    rgb[cm] += base[cm] * 0.13 * shade[cm, None]
    # deep in the heap and under the lid the gold goes to a dark orange
    deep = np.clip(1.15 - rgb[cm, 0], 0, 1)[:, None]
    rgb[cm] *= 1 - deep * np.array([0.10, 0.34, 0.60])
    # and behind the chest, along its far edges
    back = np.clip(1 - (nn * view).sum(1), 0, 1) ** 2.2 * np.clip(nn @ RIM + 0.15, 0, 1)
    rgb += (back * 0.85)[:, None] * np.array([1.0, 0.62, 0.14])

    rgb = rgb / (1 + 0.18 * rgb)
    eye = m == EYEBALL
    rgb[eye] = eye_colour(p[eye], np.clip(nn[eye] @ unit([-0.3, 0.75, 0.8]), 0, 1))

    full = np.zeros((N * N, 3), dtype=np.float32)
    full[h] = np.clip(rgb, 0, 1) ** (1 / 1.25)
    return full.reshape(N, N, 3), (ident > 0).reshape(N, N), ident.reshape(N, N), t.reshape(N, N)


def spread(mask, r):
    img = Image.fromarray((mask * 255).astype(np.uint8))
    return np.asarray(img.filter(ImageFilter.GaussianBlur(r))).astype(np.float32) / 255


def lines(rgb, solid, ident, t):
    """thin dark lines where one part ends in front of another, a heavier one round the chest"""
    part = np.zeros((N, N), dtype=bool)
    for axis in (0, 1):
        a, b = ident, np.roll(ident, 1, axis)
        jump = np.abs(t - np.roll(t, 1, axis)) > 0.05
        coin = (a >= 100) & (b >= 100)
        part |= (a != b) & (coin | jump | ((a < 100) & (b < 100) & (a > 0) & (b > 0)))
    k = N / 512
    ink = np.clip(spread(part & solid, 0.55 * k) * 1.9, 0, 0.80)[..., None]
    ink = np.where((ident >= 100)[..., None], ink * 0.62, ink)
    rgb = rgb * (1 - ink) + np.array([0.05, 0.032, 0.025]) * ink
    ring = np.clip(spread(solid, 1.6 * k) * 6.0, 0, 1)        # the line outside the shape
    alpha = np.maximum(ring, solid)
    rgb = np.where(solid[..., None], rgb, np.array([0.04, 0.026, 0.02]))
    inner = np.clip((1 - spread(solid, 1.2 * k)) * 1.6, 0, 0.85)[..., None] * solid[..., None]
    rgb = rgb * (1 - inner) + np.array([0.04, 0.026, 0.02]) * inner
    return rgb, alpha


def picture():
    rgb, solid, ident, t = render()
    rgb, alpha = lines(rgb, solid, ident, t)
    rgba = np.concatenate([rgb, alpha[..., None]], axis=2)
    img = Image.fromarray((np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8))
    return img.resize((512, 512), Image.LANCZOS)


def on_ground(img):
    """the bar's picture: the chest on a dark brown ground, the gold's glow round it, as the game's bank picture"""
    s = np.arange(512, dtype=np.float32)
    x, y = np.meshgrid(s, s)
    flat = np.stack([x.ravel() / 60, y.ravel() / 60, x.ravel() * 0], axis=1)
    mottle = fbm(flat, 5).reshape(512, 512)
    away = np.hypot(x - 270, y - 250) / 256
    warm = np.clip(1.15 - away, 0, 1)[..., None] ** 1.4
    ground = np.array([46, 29, 15]) * (0.35 + 1.35 * mottle)[..., None] + np.array([120, 66, 12]) * warm * (0.35 + 0.8 * mottle)[..., None]
    halo = np.asarray(img.getchannel("A").filter(ImageFilter.GaussianBlur(11))).astype(np.float32)[..., None] / 255
    ground = ground + np.array([210, 128, 26]) * halo * 0.55
    out = Image.fromarray(np.clip(ground, 0, 255).astype(np.uint8)).convert("RGBA")
    out.alpha_composite(img)
    return out


def in_ring(img):
    """the window's picture sits in a round frame that cuts the corners: the chest made to fit into the circle"""
    a = np.asarray(img.getchannel("A")) > 40
    ys, xs = np.nonzero(a)
    cx, cy = (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2
    for _ in range(200):                                    # the middle of the smallest circle round it
        far = np.argmax(np.hypot(xs - cx, ys - cy))
        cx, cy = cx + (xs[far] - cx) * 0.01, cy + (ys[far] - cy) * 0.01
    r = np.hypot(xs - cx, ys - cy).max() * 0.985
    return img.crop((int(cx - r), int(cy - r), int(cx + r), int(cy + r)))


def textures():
    spec = importlib.util.spec_from_file_location("textures", os.path.join(ROOT, "tools", "make-textures.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    img = picture()
    img.save(os.path.join(ICON, "BankBuddy_chest_512.png"))
    on_ground(img).save(os.path.join(ICON, "BankBuddy_bar_512.png"))
    t = textures()
    t.write_tga(t.game_grade(in_ring(img).resize((128, 128), Image.LANCZOS)), os.path.join(ROOT, "bankbuddy.tga"))
    print("wrote the chest")


if __name__ == "__main__":
    main()
