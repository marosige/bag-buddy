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
    heap = [(150, 252, 30), (215, 246, 30), (285, 248, 30), (350, 244, 30),
            (125, 282, 34), (190, 278, 34), (258, 280, 34), (326, 276, 34), (385, 262, 28),
            (100, 312, 36), (172, 308, 36), (244, 310, 36), (316, 306, 36), (372, 296, 30),
            (125, 344, 38), (200, 340, 38), (278, 340, 38), (336, 334, 32), (78, 346, 30)]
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
 <linearGradient id="lidTop" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#46607a"/><stop offset=".4" stop-color="#b8cbdd"/><stop offset="1" stop-color="#5b738d"/></linearGradient>
 <linearGradient id="woodF" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#a98354"/><stop offset=".5" stop-color="#7d6039"/><stop offset="1" stop-color="#4d3a22"/></linearGradient>
 <linearGradient id="woodR" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#5d4528"/><stop offset="1" stop-color="#3b2c1a"/></linearGradient>
 <linearGradient id="woodTop" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6b5232"/><stop offset=".4" stop-color="#b8935d"/><stop offset="1" stop-color="#7a5e3a"/></linearGradient>
 <linearGradient id="band" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c3ccd4"/><stop offset=".5" stop-color="#7d8995"/><stop offset="1" stop-color="#434d57"/></linearGradient>
 <linearGradient id="bandR" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#55606b"/><stop offset="1" stop-color="#2f3841"/></linearGradient>
 <filter id="blur" x="-20%" y="-40%" width="140%" height="180%"><feGaussianBlur stdDeviation="14"/></filter>
 <clipPath id="opening"><polygon points="50,350 350,350 425,222 125,222"/></clipPath>
 <clipPath id="gap"><polygon points="66,282 318,282 318,216 66,216"/></clipPath>
</defs>
<g transform="translate(512,0) scale(-1,1)"><g transform="translate(256,262) scale(1.14) translate(-238,-300)">
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <!-- the body, wide and low, seen from above: right side, front, and the opening -->
 <polygon points="350,350 425,222 425,294 350,422" fill="url(#woodR)"/>
 <polygon points="50,350 350,350 350,422 50,414" fill="url(#woodF)"/>
 <polygon points="50,350 350,350 425,222 125,222" fill="url(#inside)"/>
 <g stroke="none" clip-path="url(#opening)"><rect x="40" y="215" width="400" height="140" fill="url(#glow)"/></g>
 <g stroke="#1c2a3a" stroke-opacity=".55" stroke-width="3"><line x1="50" y1="386" x2="350" y2="390"/><line x1="350" y1="390" x2="425" y2="258"/></g>
 <polygon points="78,352 128,352 128,418 78,413" fill="url(#band)"/>
 <polygon points="272,352 322,352 322,421 272,419" fill="url(#band)"/>
 <polygon points="350,350 372,312 372,396 350,422" fill="url(#bandR)"/>
 <g fill="#2b333b" stroke="none"><circle cx="103" cy="368" r="5"/><circle cx="103" cy="398" r="5"/><circle cx="297" cy="368" r="5"/><circle cx="297" cy="400" r="5"/></g>
 <rect x="176" y="360" width="48" height="46" rx="8" fill="url(#gold)"/>
 <g stroke="none" fill="#2a1b05"><circle cx="200" cy="378" r="7"/><polygon points="196,382 204,382 207,396 193,396"/></g>
</g>
<g clip-path="url(#opening)"><ellipse cx="215" cy="300" rx="190" ry="60" fill="#ffc83a" opacity=".4" filter="url(#blur)"/></g>
<!-- the gold in the opening, behind the front rim -->
<g clip-path="url(#opening)">{coins}</g>
<g stroke-linejoin="round" stroke-linecap="round" stroke="{EDGE}" stroke-width="6">
 <polygon points="50,350 350,350 350,362 50,362" fill="url(#band)"/>
 <polygon points="350,350 425,222 425,234 350,362" fill="url(#bandR)"/>
 <!-- the lid: a half round, closing from the back. Its right end is a half disc, its top is round (light along the crest) -->
 <path d="M425,222 C455,226 452,266 393,278 L393,306 L425,252 Z" fill="url(#woodR)"/>
 <path d="M125,222 C200,190 350,190 425,222 L393,276 L93,276 Z" fill="url(#woodTop)"/>
 <path d="M93,276 L393,276 L393,306 L93,306 Z" fill="url(#woodF)"/>
<g fill="#2b333b" stroke="none"><circle cx="150" cy="262" r="5"/><circle cx="127" cy="295" r="5"/><circle cx="320" cy="262" r="5"/><circle cx="318" cy="295" r="5"/></g>
 <path d="M152,214 C165,208 180,206 196,206 L156,276 L110,276 Z" fill="url(#band)"/>
 <polygon points="110,276 156,276 156,306 110,306" fill="url(#band)"/>
 <path d="M330,206 C346,206 362,208 376,214 L342,276 L296,276 Z" fill="url(#band)"/>
 <polygon points="296,276 342,276 342,306 296,306" fill="url(#band)"/>
</g>
<!-- the buddy, on the lid, seen from outside -->
<g stroke-linejoin="round">
 <ellipse cx="196" cy="244" rx="24" ry="26" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <ellipse cx="262" cy="244" rx="24" ry="26" fill="url(#eye)" stroke="{EDGE}" stroke-width="5"/>
 <circle cx="202" cy="249" r="11.5" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="199" cy="244" r="4" fill="#fff"/>
 <circle cx="268" cy="249" r="11.5" fill="#3b2412" stroke="{EDGE}" stroke-width="3"/><circle cx="265" cy="244" r="4" fill="#fff"/>
 <g fill="none" stroke-linecap="round">
  <path d="M168 222 Q195 208 222 220" stroke="{EDGE}" stroke-width="9"/><path d="M170 221 Q195 211 220 220" stroke="#c98a45" stroke-width="4"/>
  <path d="M234 220 Q261 208 288 222" stroke="{EDGE}" stroke-width="9"/><path d="M236 220 Q261 211 286 221" stroke="#c98a45" stroke-width="4"/>
 </g>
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
