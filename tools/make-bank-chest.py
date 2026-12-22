"""Draws Bank Buddy's chest in three quarters (owner, 2026-12-22: "from an angle like the game's chest, 2.5D, the lid
closing a little, the eyes and eyebrows peeking out"): a blue-grey steel chest with gold bands seen from the front right
and above, the lid closing from the back with the buddy's eyes and eyebrows on its outside, the opening full of gold coins.

    python3 tools/make-bank-chest.py

Writes icon/BankBuddy_chest.svg, renders it with a headless Chromium (as tools/make-textures.py does) into
icon/BankBuddy_chest_512.png (transparent round it) and icon/BankBuddy_bar_512.png (the chest on a dark ground of its own,
the bag bar's picture), and writes bankbuddy.tga (128x128, transparent). tools/make-textures.py then makes bankbuddy-bar.tga.
Needs Pillow and numpy.
"""
import importlib.util
import os
import struct
import subprocess
import sys

import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ICON = os.path.join(ROOT, "icon")
EDGE = "#0e1620"


def chest(extra=""):
    coins = ""
    # a heap of coins in the opening, drawn back to front
    heap = [(150, 232, 30), (215, 226, 30), (285, 228, 30), (350, 224, 30),
            (125, 266, 34), (190, 260, 34), (258, 262, 34), (326, 258, 34), (378, 246, 28),
            (105, 300, 36), (175, 294, 36), (246, 296, 36), (318, 292, 36), (370, 280, 30),
            (130, 336, 38), (205, 330, 38), (282, 330, 38), (350, 322, 32), (88, 338, 30)]
    for x, y, r in heap:
        ry = r * 0.42
        coins += (f'<ellipse cx="{x}" cy="{y + 7}" rx="{r}" ry="{ry:.1f}" fill="#9a6a14" stroke="{EDGE}" stroke-width="4"/>'
                  f'<ellipse cx="{x}" cy="{y}" rx="{r}" ry="{ry:.1f}" fill="url(#coin)" stroke="{EDGE}" stroke-width="4"/>'
                  f'<ellipse cx="{x}" cy="{y - 2}" rx="{r * 0.62:.1f}" ry="{r * 0.2:.1f}" fill="none" stroke="#fff3b8" stroke-opacity=".55" stroke-width="2.5"/>')
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">
<defs>
 <linearGradient id="steelF" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8aa3bc"/><stop offset=".45" stop-color="#5d7690"/><stop offset="1" stop-color="#33465b"/></linearGradient>
 <linearGradient id="steelR" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#3a4f66"/><stop offset="1" stop-color="#24364a"/></linearGradient>
 <linearGradient id="steelT" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#b8cbdd"/><stop offset="1" stop-color="#6f88a2"/></linearGradient>
 <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff0a6"/><stop offset=".4" stop-color="#f0bd36"/><stop offset=".8" stop-color="#b97f13"/><stop offset="1" stop-color="#80520c"/></linearGradient>
 <linearGradient id="goldR" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#b8801a"/><stop offset="1" stop-color="#7a4f0c"/></linearGradient>
 <radialGradient id="coin" cx=".4" cy=".3" r=".9"><stop offset="0" stop-color="#fff2b0"/><stop offset=".5" stop-color="#f3c43e"/><stop offset="1" stop-color="#b9811a"/></radialGradient>
 <linearGradient id="inside" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0a1119"/><stop offset="1" stop-color="#1d2b3b"/></linearGradient>
 <radialGradient id="glow" cx=".5" cy=".75" r=".7"><stop offset="0" stop-color="#ffd870" stop-opacity=".55"/><stop offset="1" stop-color="#ffd870" stop-opacity="0"/></radialGradient>
 <radialGradient id="eye" cx=".4" cy=".35" r=".8"><stop offset="0" stop-color="#ffffff"/><stop offset=".7" stop-color="#e9e2cf"/><stop offset="1" stop-color="#b7ac91"/></radialGradient>
 <linearGradient id="lidIn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0a1119"/><stop offset="1" stop-color="#22344a"/></linearGradient>
 <radialGradient id="glow2" cx=".5" cy="1" r=".8"><stop offset="0" stop-color="#ffd870" stop-opacity=".45"/><stop offset="1" stop-color="#ffd870" stop-opacity="0"/></radialGradient>
 <clipPath id="opening"><polygon points="70,350 330,350 410,190 150,190"/></clipPath>
 <clipPath id="gap"><polygon points="66,282 318,282 318,216 66,216"/></clipPath>
</defs>
<g transform="translate(256,262) scale(1.15) translate(-250,-300)">
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <!-- the body seen from above: right side, front, and the opening -->
 <polygon points="330,350 410,190 410,284 330,442" fill="url(#steelR)"/>
 <polygon points="70,350 330,350 330,442 70,432" fill="url(#steelF)"/>
 <polygon points="70,350 330,350 410,190 150,190" fill="url(#inside)"/>
 <g stroke="none" clip-path="url(#opening)"><rect x="60" y="180" width="360" height="180" fill="url(#glow)"/></g>
 <g stroke="#1c2a3a" stroke-opacity=".55" stroke-width="3"><line x1="70" y1="392" x2="330" y2="398"/><line x1="330" y1="398" x2="410" y2="238"/></g>
 <polygon points="96,352 146,352 146,436 96,431" fill="url(#gold)"/>
 <polygon points="252,352 302,352 302,441 252,438" fill="url(#gold)"/>
 <polygon points="330,350 352,306 352,398 330,442" fill="url(#goldR)"/>
 <g fill="#5a3a06" stroke="none"><circle cx="121" cy="372" r="6"/><circle cx="121" cy="416" r="6"/><circle cx="277" cy="372" r="6"/><circle cx="277" cy="418" r="6"/></g>
 <rect x="176" y="362" width="46" height="52" rx="8" fill="url(#gold)"/>
 <g stroke="none" fill="#2a1b05"><circle cx="199" cy="382" r="7"/><polygon points="195,386 203,386 206,402 192,402"/></g>
</g>
<!-- the gold in the opening, behind the front rim -->
<g clip-path="url(#opening)">{coins}</g>
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <polygon points="70,350 330,350 330,362 70,362" fill="url(#gold)"/>
 <polygon points="330,350 410,190 410,202 330,362" fill="url(#goldR)"/>
 <!-- the lid, closing: hinged at the back, its right end, its top seen from outside, the lip -->
 <polygon points="410,190 350,250 350,280 410,220" fill="url(#steelR)"/>
 <polygon points="150,190 410,190 350,250 90,250" fill="url(#steelT)"/>
 <polygon points="90,250 350,250 350,280 90,280" fill="url(#steelF)"/>
 <polygon points="150,190 410,190 424,184 164,184" fill="url(#steelF)" stroke-width="4"/>
 <!-- gold straps over the lid -->
 <polygon points="176,190 214,190 154,250 116,250" fill="url(#gold)"/>
 <polygon points="116,250 154,250 154,280 116,280" fill="url(#gold)"/>
  <polygon points="346,190 384,190 324,250 286,250" fill="url(#gold)"/>
 <polygon points="286,250 324,250 324,280 286,280" fill="url(#gold)"/>
 </g>
<!-- the buddy, on the lid, seen from outside -->
<g stroke-linejoin="round">
 <ellipse cx="205" cy="220" rx="25" ry="28" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <ellipse cx="270" cy="220" rx="25" ry="28" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <circle cx="211" cy="225" r="12" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="208" cy="220" r="4.2" fill="#fff"/>
 <circle cx="276" cy="225" r="12" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="273" cy="220" r="4.2" fill="#fff"/>
 <g fill="none" stroke-linecap="round">
  <path d="M178 196 Q205 182 232 194" stroke="{EDGE}" stroke-width="9"/><path d="M180 195 Q205 185 230 194" stroke="#c98a45" stroke-width="4"/>
  <path d="M243 194 Q270 182 297 196" stroke="{EDGE}" stroke-width="9"/><path d="M245 194 Q270 185 295 195" stroke="#c98a45" stroke-width="4"/>
 </g>
</g>
</g>
{extra}
</svg>'''


def textures():
    spec = importlib.util.spec_from_file_location("mt", os.path.join(ROOT, "tools", "make-textures.py"))
    mt = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mt)
    return mt


def chrome_path():
    return textures().chrome_path()


def render(svg, png, transparent=True):
    bg = "00000000" if transparent else "ffffffff"
    subprocess.run([chrome_path(), "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
                    f"--default-background-color={bg}", "--window-size=512,512",
                    "--screenshot=" + png, "file://" + os.path.abspath(svg)], check=True, capture_output=True)


def write_tga(img, path):
    rgba = np.asarray(img.convert("RGBA")).astype(np.uint8)
    header = bytearray(18)
    header[2] = 2
    header[12:14] = struct.pack("<H", rgba.shape[1])
    header[14:16] = struct.pack("<H", rgba.shape[0])
    header[16] = 32
    header[17] = 0x08
    with open(path, "wb") as f:
        f.write(bytes(header))
        f.write(rgba[..., [2, 1, 0, 3]][::-1].tobytes())


def main():
    svg = os.path.join(ICON, "BankBuddy_chest.svg")
    open(svg, "w").write(chest())
    png = os.path.join(ICON, "BankBuddy_chest_512.png")
    render(svg, png)
    img = Image.open(png).convert("RGBA")
    write_tga(textures().game_grade(img.resize((128, 128), Image.LANCZOS)), os.path.join(ROOT, "bankbuddy.tga"))
    # the bar's picture: the chest filling most of a dark ground, mottled like the bag's
    ground = Image.new("RGBA", (512, 512), (22, 30, 40, 255))
    rng = np.random.default_rng(7)
    noise = Image.fromarray(rng.integers(0, 40, (64, 64), dtype=np.uint8)).resize((512, 512), Image.BICUBIC)
    n = np.asarray(noise).astype(np.float32)[..., None] / 40.0
    g = np.asarray(ground).astype(np.float32)
    g[..., :3] = g[..., :3] + n * np.array([22, 30, 40], dtype=np.float32) * 0.8
    ground = Image.fromarray(np.clip(g, 0, 255).astype(np.uint8))
    box = img.crop((38, 50, 492, 470)).resize((476, 440), Image.LANCZOS)
    ground.paste(box, (18, 58), box)
    ground.save(os.path.join(ICON, "BankBuddy_bar_512.png"))
    print("wrote the chest")


if __name__ == "__main__":
    main()
