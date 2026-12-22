"""(Superseded 2026-12-22 by tools/make-bank-chest.py, the three-quarter chest; kept as history.)

Draws Bank Buddy's chest (bankbuddy.tga, 0.1.396): a blue-grey steel chest with gold bands and an
open lid over a heap of gold coins, after the game's own bank icon (the Camelot bank tab's
INV_SideTab_Bank_c60), in Bag Buddy's cartoon style: a dark outline round every part, soft light from
the top left, and the buddy's eyes looking out of the lid. Replaces 0.1.381's wooden chest
(icon/BankBuddy_icon.svg stays as history).

    python3 tools/make-bank-icon.py [out_dir]

Needs Pillow and numpy (pip install pillow numpy). Draws at 2x and halves it, writes
icon/BankBuddy_chest_512.png (the picture, transparent round it) and bankbuddy.tga: 128x128, 32 bit,
rows bottom-up, descriptor 0x08 like the other textures of the addon (the game restarts to load a
changed texture).

0.1.399: also icon/BankBuddy_bar_512.png, the chest 1.25 times closer on a steel-blue square of its own
(the eyes, the coins, the band and the lock): the bag bar's picture, filling the slot like a game icon.
tools/make-textures.py turns it into bankbuddy-bar.tga.
"""
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = sys.argv[1] if len(sys.argv) > 1 else ROOT
S = 2                       # drawing scale: the picture is drawn at 1024 and halved
W = 512 * S

STEEL = [(0.0, "#b7c9da"), (0.35, "#7189a2"), (0.75, "#41566d"), (1.0, "#2a3b4e")]
STEEL_SIDE = [(0.0, "#2f4256"), (0.5, "#7c94ad"), (1.0, "#34485d")]
INSIDE = [(0.0, "#101923"), (1.0, "#27384a")]
GOLD = [(0.0, "#fff0a6"), (0.4, "#f0bd36"), (0.8, "#b97f13"), (1.0, "#80520c")]
GOLD_SIDE = [(0.0, "#a8700f"), (0.45, "#ffe27a"), (1.0, "#a8700f")]
COIN = [(0.0, "#fff2b0"), (0.5, "#f3c43e"), (1.0, "#c0881a")]
EDGE = "#0f1822"            # the outline of every part


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def ramp(stops, t):
    """colours along 0..1 (t is an array)"""
    xs = [s[0] for s in stops]
    out = np.zeros(t.shape + (3,), dtype=np.float32)
    for c in range(3):
        out[..., c] = np.interp(t, xs, [rgb(s[1])[c] for s in stops])
    return out


def gradient(box, stops, horizontal=False, slant=0.0):
    """an RGB picture of the whole canvas, graded across box = (x0, y0, x1, y1)"""
    x0, y0, x1, y1 = [v * S for v in box]
    ys, xs = np.mgrid[0:W, 0:W].astype(np.float32)
    if horizontal:
        t = (xs - x0) / max(1, x1 - x0)
    else:
        t = (ys - y0) / max(1, y1 - y0) + slant * (xs - x0) / max(1, x1 - x0)
    return ramp(stops, np.clip(t, 0, 1))


canvas = np.zeros((W, W, 4), dtype=np.float32)   # premultiplied would blur the edges: straight alpha, composited by hand


def paint(color_rgb, mask, alpha=1.0):
    """colour (H, W, 3) or a tuple, over the canvas where mask (0..1) is"""
    m = (np.asarray(mask, dtype=np.float32) / 255.0 * alpha)[..., None]
    col = np.asarray(color_rgb, dtype=np.float32)
    if col.ndim == 1:
        col = np.broadcast_to(col, (W, W, 3))
    a0 = canvas[..., 3:4]
    a1 = m + a0 * (1 - m)
    safe = np.where(a1 == 0, 1, a1)
    canvas[..., :3] = (col * m + canvas[..., :3] * a0 * (1 - m)) / safe
    canvas[..., 3:4] = a1


def shape(draw_fn):
    im = Image.new("L", (W, W), 0)
    draw_fn(ImageDraw.Draw(im))
    return im


def grow(mask, px):
    """a mask a few pixels wider all round (the outline)"""
    k = int(px * S) * 2 + 1
    return mask.filter(ImageFilter.MaxFilter(k if k % 2 else k + 1))


def part(mask, stops, box, outline=5, horizontal=False, slant=0.0):
    """a part with its dark outline"""
    if outline:
        paint(rgb(EDGE), np.asarray(grow(mask, outline)))
    paint(gradient(box, stops, horizontal, slant), np.asarray(mask))


def rrect(box, r):
    x0, y0, x1, y1 = [v * S for v in box]
    return shape(lambda d: d.rounded_rectangle((x0, y0, x1, y1), radius=r * S, fill=255))


def ellipse(cx, cy, rx, ry):
    return shape(lambda d: d.ellipse(((cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S), fill=255))


def poly(points):
    return shape(lambda d: d.polygon([(x * S, y * S) for x, y in points], fill=255))


def clip(a, b):
    return Image.fromarray(np.minimum(np.asarray(a), np.asarray(b)))


def line(mask_box, color, alpha, clip_to):
    """a flat strip over a part (plank lines, glints), only where the part is"""
    strip = shape(lambda d: d.rectangle([v * S for v in mask_box], fill=255))
    paint(rgb(color), np.asarray(clip(strip, clip_to)), alpha)


# --- under it all: a soft shadow ------------------------------------------------------------------
shadow = ellipse(256, 466, 196, 20).filter(ImageFilter.GaussianBlur(14 * S))
paint(rgb("#000000"), np.asarray(shadow), 0.55)

# --- the lid, open and standing at the back --------------------------------------------------------
lid = rrect((92, 52, 420, 292), 44)
part(lid, STEEL, (92, 52, 420, 292), outline=6, slant=0.3)
inner = rrect((118, 78, 394, 292), 28)
part(inner, INSIDE, (118, 78, 394, 292), outline=4)
# a gold rim round the lid's inside and a light edge along its top
rim = np.asarray(grow(inner, 3)).astype(np.int16) - np.asarray(inner).astype(np.int16)
paint(gradient((118, 78, 394, 292), GOLD, False), np.clip(rim, 0, 255).astype(np.uint8), 0.9)
# the lid's own plank lines on the inside
for y in (122, 168, 214):
    line((118, y, 394, y + 4), "#000000", 0.28, inner)

# --- the buddy's eyes, looking out of the dark lid like the backpack's (the name says buddy) ---------------
for ex in (208, 304):
    white = ellipse(ex, 122, 33, 37)
    part(white, [(0.0, "#ffffff"), (1.0, "#cfd8e0")], (ex - 33, 85, ex + 33, 159), outline=4)
    pupil = ellipse(ex + 4, 128, 17, 21)
    paint(rgb("#141b24"), np.asarray(pupil))
    paint(rgb("#ffffff"), np.asarray(ellipse(ex + 10, 119, 6, 7)))

# --- the gold: a heap of coins over the inside ------------------------------------------------------
rows = [
    (176, 28, 12, [256]),
    (196, 31, 14, [208, 258, 306]),
    (219, 33, 15, [176, 224, 272, 320, 358]),
    (243, 34, 16, [150, 196, 246, 296, 342, 380]),
    (265, 34, 16, [132, 178, 226, 276, 324, 372, 404]),
]
for row_y, rx, ry, xs in rows:
    for i, x in enumerate(xs):
        y = row_y + (3 if i % 2 else -2)
        coin = ellipse(x, y, rx, ry)
        part(coin, COIN, (x - rx, y - ry, x + rx, y + ry), outline=3.5)
        # the stamped rim and a glint
        face = ellipse(x, y, rx - 7, ry - 5)
        ring = np.clip(np.asarray(grow(face, 1.5)).astype(np.int16) - np.asarray(face).astype(np.int16), 0, 255)
        paint(rgb("#a86f10"), ring.astype(np.uint8), 0.8)
        paint(rgb("#ffe58a"), np.asarray(face), 0.35)
        glint = ellipse(x - rx * 0.35, y - ry * 0.35, rx * 0.22, ry * 0.2)
        paint(rgb("#ffffff"), np.asarray(glint), 0.75)

# --- the body: steel, with gold corners and a gold band along the top ----------------------------------
body = shape(lambda d: d.rounded_rectangle((74 * S, 268 * S, 438 * S, 458 * S), radius=30 * S, fill=255))
body = Image.fromarray(np.maximum(np.asarray(body), np.asarray(rrect((74, 268, 438, 330), 4))))
part(body, STEEL, (74, 268, 438, 458), outline=6)
for y in (330, 372, 414):
    line((74, y, 438, y + 4), "#0f1822", 0.3, body)
    line((74, y + 4, 438, y + 7), "#ffffff", 0.1, body)

band = rrect((66, 254, 446, 304), 10)
part(band, GOLD, (66, 254, 446, 304), outline=6)
line((72, 258, 440, 264), "#ffffff", 0.35, band)

for x0, x1 in ((74, 126), (386, 438)):
    strap = shape(lambda d: d.rounded_rectangle((x0 * S, 298 * S, x1 * S, 458 * S), radius=20 * S, fill=255))
    strap = Image.fromarray(np.maximum(np.asarray(strap), np.asarray(rrect((x0, 298, x1, 360), 2))))
    part(strap, GOLD_SIDE, (x0, 298, x1, 458), outline=5, horizontal=True)
    for y in (330, 420):
        rv = ellipse((x0 + x1) / 2, y, 7.5, 7.5)
        part(rv, GOLD, ((x0 + x1) / 2 - 8, y - 8, (x0 + x1) / 2 + 8, y + 8), outline=2.5)

# the lock
plate = rrect((222, 290, 290, 372), 12)
part(plate, GOLD, (222, 290, 290, 372), outline=6)
line((226, 294, 286, 300), "#ffffff", 0.4, plate)
hole = ellipse(256, 322, 11, 11)
paint(rgb(EDGE), np.asarray(hole))
paint(rgb(EDGE), np.asarray(poly([(248, 326), (264, 326), (268, 352), (244, 352)])))

# a little light from the top left over the whole picture, clipped to what is drawn
alpha = canvas[..., 3]
ys, xs = np.mgrid[0:W, 0:W].astype(np.float32)
glow = np.clip(1 - np.hypot(xs - 150 * S, ys - 110 * S) / (260 * S), 0, 1) ** 2
paint((255, 255, 255), np.clip(glow * 255 * 0.16, 0, 255).astype(np.uint8) * (alpha > 0.5))

# --- out ------------------------------------------------------------------------------------------------
out = canvas.copy()
out[..., 3] *= 255
img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
big = img.resize((512, 512), Image.LANCZOS)
png = os.path.join(OUT, "icon", "BankBuddy_chest_512.png") if OUT == ROOT else os.path.join(OUT, "BankBuddy_chest_512.png")
os.makedirs(os.path.dirname(png), exist_ok=True)
big.save(png)

small = img.resize((128, 128), Image.LANCZOS)
rgba = np.asarray(small).astype(np.uint8)
header = bytearray(18)
header[2] = 2
header[12:14] = struct.pack("<H", 128)
header[14:16] = struct.pack("<H", 128)
header[16] = 32
header[17] = 0x08                       # 8 alpha bits, origin bottom left
bgra = rgba[..., [2, 1, 0, 3]][::-1]    # bottom-up rows, B G R A
tga = os.path.join(OUT, "bankbuddy.tga") if OUT == ROOT else os.path.join(OUT, "bankbuddy.tga")
with open(tga, "wb") as f:
    f.write(bytes(header))
    f.write(bgra.tobytes())
print("wrote", png, "and", tga)

# --- the bag bar's picture (0.1.399, owner: a close-up like the round icon) ---------------------------------
ZOOM, CX, CY = 1.25, 256, 258
half = int(round(256 * S / ZOOM))
cx, cy = CX * S, CY * S
crop = img.crop((cx - half, cy - half, cx + half, cy + half)).resize((512, 512), Image.LANCZOS)
yy, xx = np.mgrid[0:512, 0:512].astype(np.float32) / 511
fade = np.clip(0.75 * yy + 0.25 * xx, 0, 1)[..., None]
back = np.asarray(rgb("#4a6684"), np.float32) * (1 - fade) + np.asarray(rgb("#1b2837"), np.float32) * fade
square = Image.fromarray(np.dstack([back, np.full((512, 512), 255.0)]).astype(np.uint8))
square.alpha_composite(crop)
bar = os.path.join(OUT, "icon", "BankBuddy_bar_512.png") if OUT == ROOT else os.path.join(OUT, "BankBuddy_bar_512.png")
square.save(bar)
print("wrote", bar)
