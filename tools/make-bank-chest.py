"""Draws Bank Buddy's chest in three quarters (owner, 2026-12-22: "from an angle like the game's chest, 2.5D, the lid
closing a little, the eyes and eyebrows peeking out"): a blue-grey steel chest with gold bands seen from the front right
and a little above, the lid half closed over a heap of gold, the buddy's eyes in the gap and its eyebrows on the lid's lip.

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
    heap = [(150, 262, 30), (205, 254, 30), (262, 258, 30), (320, 252, 30), (365, 248, 28),
            (178, 272, 30), (236, 270, 30), (296, 270, 30), (350, 262, 30)]
    for x, y, r in heap:
        coins += (f'<ellipse cx="{x}" cy="{y}" rx="{r}" ry="{r * 0.42:.1f}" fill="url(#coin)" stroke="{EDGE}" stroke-width="4"/>'
                  f'<ellipse cx="{x}" cy="{y - 3}" rx="{r * 0.62:.1f}" ry="{r * 0.2:.1f}" fill="none" stroke="#fff3b8" stroke-opacity=".55" stroke-width="2.5"/>')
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
 <clipPath id="opening"><polygon points="66,282 318,282 438,238 186,238"/></clipPath>
 <clipPath id="gap"><polygon points="66,282 318,282 318,216 66,216"/></clipPath>
</defs>
<g transform="translate(256,268) scale(1.12) translate(-252,-282)">
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <!-- the lid, standing open behind and leaning a little forward as it closes: its inner face, thickness and right end -->
 <polygon points="438,238 408,102 424,98 454,234" fill="url(#steelR)"/>
 <polygon points="186,238 438,238 408,102 156,102" fill="url(#lidIn)"/>
 <polygon points="156,102 408,102 424,98 172,98" fill="url(#steelT)"/>
 <polygon points="156,102 186,238 172,238 142,102" fill="url(#steelF)" stroke-width="5"/>
 <!-- the gold trim round the inner face -->
 <polygon points="196,226 428,226 400,114 168,114" fill="none" stroke="#e7b238" stroke-width="7"/>
 <g stroke="none"><polygon points="186,238 438,238 408,102 156,102" fill="url(#glow2)"/></g>
</g>
<!-- the buddy, on the lid -->
<g stroke-linejoin="round">
 <ellipse cx="236" cy="172" rx="32" ry="38" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <ellipse cx="334" cy="172" rx="32" ry="38" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <circle cx="246" cy="178" r="16" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="242" cy="172" r="5.5" fill="#fff"/>
 <circle cx="344" cy="178" r="16" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="340" cy="172" r="5.5" fill="#fff"/>
 <g fill="none" stroke-linecap="round">
  <path d="M200 128 Q232 108 268 124" stroke="{EDGE}" stroke-width="10"/><path d="M202 127 Q232 111 266 124" stroke="#c98a45" stroke-width="4.5"/>
  <path d="M302 124 Q336 108 368 128" stroke="{EDGE}" stroke-width="10"/><path d="M304 124 Q336 111 366 127" stroke="#c98a45" stroke-width="4.5"/>
 </g>
</g>
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <!-- the body: right side, front, then the dark opening -->
 <polygon points="318,282 438,238 438,404 318,452" fill="url(#steelR)"/>
 <polygon points="66,282 318,282 318,452 66,418" fill="url(#steelF)"/>
 <polygon points="66,282 318,282 438,238 186,238" fill="url(#inside)"/>
 <g stroke="none" clip-path="url(#opening)"><rect x="60" y="230" width="390" height="60" fill="url(#glow)"/></g>
 <g stroke="#1c2a3a" stroke-opacity=".55" stroke-width="3"><line x1="66" y1="346" x2="318" y2="354"/><line x1="318" y1="354" x2="438" y2="322"/></g>
 <polygon points="92,284 142,284 142,424 92,419" fill="url(#gold)"/>
 <polygon points="244,284 294,284 294,445 244,440" fill="url(#gold)"/>
 <polygon points="318,282 340,274 340,444 318,452" fill="url(#goldR)"/>
 <g fill="#5a3a06" stroke="none"><circle cx="117" cy="318" r="6"/><circle cx="117" cy="388" r="6"/><circle cx="269" cy="318" r="6"/><circle cx="269" cy="394" r="6"/></g>
 <rect x="172" y="324" width="46" height="56" rx="8" fill="url(#gold)"/>
 <g stroke="none" fill="#2a1b05"><circle cx="195" cy="346" r="7"/><polygon points="191,350 199,350 202,368 188,368"/></g>
</g>
<!-- the coins in the opening, behind the front rim -->
<g clip-path="url(#opening)">{coins}</g>
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <polygon points="66,282 318,282 318,294 66,294" fill="url(#gold)"/>
 <polygon points="318,282 438,238 438,250 318,294" fill="url(#goldR)"/>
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
