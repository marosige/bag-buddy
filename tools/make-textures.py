"""Turns the logo renders into the game's textures (0.1.399): icon.tga, portrait.tga and the two pictures
for the bag bar, bagbuddy-bar.tga and bankbuddy-bar.tga (the flap with its eyes and the buckle, the chest's
face and coins, each a close-up that fills the whole slot like a game icon).

    python3 tools/make-textures.py [--no-render]

Needs Pillow and numpy (pip install pillow numpy). First the SVGs that tools/make-icon.py writes are
rendered at 512x512 with a headless Chromium (set CHROME to its path; Playwright's chrome-headless-shell
is found by itself) into icon/BagBuddy_icon_512.png, icon/BagBuddy_portrait_512.png and
icon/BagBuddy_bar_512.png; --no-render keeps the PNGs that are there. Bank Buddy's close-up comes from
tools/make-bank-icon.py (icon/BankBuddy_bar_512.png). Every texture is 128x128, 32 bit, rows bottom-up,
descriptor 0x08 like the others (the game restarts to load a new or changed texture). The two bar
pictures get a thin dark rim and a faint light line inside it, like the game's own icons.
"""
import glob
import os
import struct
import subprocess
import sys

import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SIZE = 128

# render source, rendered picture
RENDERS = (
    ("BagBuddy_icon.svg", "BagBuddy_icon_512.png"),
    ("BagBuddy_portrait.svg", "BagBuddy_portrait_512.png"),
    ("BagBuddy_bar.svg", "BagBuddy_bar_512.png"),
)
# picture, texture, rim
TEXTURES = (
    ("BagBuddy_icon_512.png", "icon.tga", False),
    ("BagBuddy_portrait_512.png", "portrait.tga", False),
    ("BagBuddy_portrait_512.png", "bagbuddy-bar.tga", True),
    ("BankBuddy_bar_512.png", "bankbuddy-bar.tga", True),
)
# (owner, 2026-12-22: "too zoomed in, I want the game's feel") the game's bag icons show the whole bag with a little air round
# it: the bar's picture is the whole backpack out of the portrait, cropped to it with a margin, not the close-up of the flap
CROPS = {"bagbuddy-bar.tga": (80, 70, 440, 430)}
BROWN_GROUND = ("bagbuddy-bar.tga",)


def chrome_path():
    path = os.environ.get("CHROME")
    if path:
        return path
    found = glob.glob(os.path.expanduser("~/Library/Caches/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell"))
    found += glob.glob(os.path.expanduser("~/.cache/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell"))
    if not found:
        sys.exit("No headless Chromium found: set CHROME, or use --no-render")
    return sorted(found)[-1]


def render(svg, png):
    subprocess.run([chrome_path(), "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
                    "--default-background-color=00000000", "--window-size=512,512",
                    "--screenshot=" + png, "file://" + os.path.abspath(svg)], check=True, capture_output=True)


def with_rim(img):
    """a thin dark rim round the picture and a faint light line inside it"""
    rgba = np.asarray(img).astype(np.float32)
    h, w = rgba.shape[:2]
    ys, xs = np.mgrid[0:h, 0:w]
    edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, h - 1 - ys))
    dark = (edge < 2)[..., None]
    light = (edge == 2)[..., None]
    rgba[..., :3] = np.where(dark, rgba[..., :3] * 0.15, rgba[..., :3])
    rgba[..., :3] = np.where(light, rgba[..., :3] * 0.86 + 255 * 0.14, rgba[..., :3])
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8))


def brown_background(img):
    """(owner, 2026-12-22: the game's bag icons have a dark brown background) the portrait's blue mottled ground becomes a
    dark brown one of the same lightness (the texture stays); the leather, the eyes and the outline are not blue, so they stay"""
    rgba = np.asarray(img.convert("RGBA")).astype(np.float32)
    r, g, b = rgba[..., 0], rgba[..., 1], rgba[..., 2]
    mask = np.clip((b - r - 8.0) / 24.0, 0, 1)[..., None]
    luma = (rgba[..., :3] * np.array([0.299, 0.587, 0.114], dtype=np.float32)).sum(axis=2, keepdims=True)
    # the mottling is kept and made stronger round a mid brown: a brown ground with a pattern in it, under the brown bag
    inside = mask > 0.5
    mean = float(luma[inside].mean()) if inside.any() else 100.0
    mottle = np.clip((luma - mean) * 2.4 + 92.0, 24, 170)
    brown = mottle * np.array([1.0, 0.46, 0.16], dtype=np.float32)
    rgba[..., :3] = rgba[..., :3] * (1 - mask) + brown * mask
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8))


def game_grade(img):
    """(owner, 2026-12-22: "darker, like the game's, keep the eyes") the game's icons are painted dark: deep shadows, muted
    colour, a little light from the top and a dark edge. A gamma keeps the highlights (the eyes) and sinks the middle tones,
    the colour is eased back, the top gets a little light and the corners a little shade."""
    rgba = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
    rgb, alpha = rgba[..., :3], rgba[..., 3:]
    luma = (rgb * np.array([0.299, 0.587, 0.114], dtype=np.float32)).sum(axis=2, keepdims=True)
    rgb = luma + (rgb - luma) * 0.82                       # a little less colour
    rgb = np.clip(rgb, 0, 1) ** 1.35                       # deeper middle tones, the highlights stay
    h, w = rgb.shape[:2]
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    top = 1.06 - 0.16 * (ys / (h - 1))                     # light from above
    dx, dy = (xs - (w - 1) / 2) / (w / 2), (ys - (h - 1) / 2) / (h / 2)
    shade = 1.0 - 0.30 * np.clip(dx * dx + dy * dy - 0.35, 0, 1)   # dark corners
    rgb = rgb * (top * shade)[..., None]
    rgb = rgb * np.array([1.0, 0.98, 0.95], dtype=np.float32) # a warm shadow
    out = np.concatenate([np.clip(rgb, 0, 1), alpha], axis=2)
    return Image.fromarray((out * 255 + 0.5).astype(np.uint8))


def write_tga(img, path):
    rgba = np.asarray(img.convert("RGBA")).astype(np.uint8)
    header = bytearray(18)
    header[2] = 2
    header[12:14] = struct.pack("<H", rgba.shape[1])
    header[14:16] = struct.pack("<H", rgba.shape[0])
    header[16] = 32
    header[17] = 0x08                       # 8 alpha bits, origin bottom left
    bgra = rgba[..., [2, 1, 0, 3]][::-1]    # bottom-up rows, B G R A
    with open(path, "wb") as f:
        f.write(bytes(header))
        f.write(bgra.tobytes())


def texture(picture, rim, crop=None, brown=False):
    """the 512 picture at 128x128 (Pillow blends the colour with its alpha first, so no dark fringes)"""
    img = Image.open(picture).convert("RGBA")
    if crop:
        img = img.crop(crop)
    if brown:
        img = brown_background(img)
    small = game_grade(img.resize((SIZE, SIZE), Image.LANCZOS))
    return with_rim(small) if rim else small


def main():
    icons = os.path.join(ROOT, "icon")
    if "--no-render" not in sys.argv:
        for svg, png in RENDERS:
            render(os.path.join(icons, svg), os.path.join(icons, png))
            print("rendered", png)
    for picture, tga, rim in TEXTURES:
        write_tga(texture(os.path.join(icons, picture), rim, CROPS.get(tga), tga in BROWN_GROUND), os.path.join(ROOT, tga))
        print("wrote", tga)


if __name__ == "__main__":
    main()
