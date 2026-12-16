"""Draws icon/BagBuddy_icon.svg (reuses the filters and gradients of Trainer Buddy's icon).

    python3 tools/make-icon.py [path/to/TrainerBuddy_icon.svg]
    then render: Playwright screenshot of the SVG at 512x512 -> icon/BagBuddy_icon_512.png
    and: convert icon/BagBuddy_icon_512.png -resize 128x128 -alpha on -depth 8 -define tga:rle=false -flip icon.tga

The window portrait is the same picture zoomed out (the round frame crops the corners):
    render icon/BagBuddy_portrait.svg the same way, flatten on #1c1c1e -> portrait.tga (same 18-byte header as icon.tga, rows bottom-up;
    newer ImageMagick marks a flipped TGA as top-down, check with `xxd -l 18`)

The action bar's backpack (backpack.tga, 0.1.359): icon/BagBuddy_backpack.svg is the icon without the
stone, the grain and the border. Its alpha at 128x128, cropped to the bag (466x466+29+33 of 512),
applied to BagBuddy_icon_512.png cropped the same way; bottom-up rows, descriptor 0x08.

Bank Buddy's chest (bankbuddy.tga, 0.1.381: the 0.1.360 chest with grey metal edges, bands and straps
on light grey wood; replaced 0.1.373's vault): icon/BankBuddy_icon.svg, transparent around it, rendered
at 512x512 -> icon/BankBuddy_icon_preview.png, then -resize 128x128 -alpha on -depth 8
-define tga:rle=false; ImageMagick writes it top-down (descriptor 0x28): reverse the rows and set
byte 17 to 0x08, as the other textures.
"""
import os, sys
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "..", "trainer-buddy", "icon", "TrainerBuddy_icon.svg")
src = open(SRC).read()
head = src[:src.index('</defs>')]
tail = src[src.index('<!-- grain over everything -->'):]

extra = '''
    <linearGradient id="bagbody" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#b9772f"/><stop offset="0.55" stop-color="#8a5120"/><stop offset="1" stop-color="#4a270d"/>
    </linearGradient>
    <linearGradient id="bagflap" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#d1904a"/><stop offset="0.5" stop-color="#9f6126"/><stop offset="1" stop-color="#5c3211"/>
    </linearGradient>
    <linearGradient id="bagside" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#3a1d09"/><stop offset="0.5" stop-color="#8a5120"/><stop offset="1" stop-color="#4a270d"/>
    </linearGradient>
    <linearGradient id="strap" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#4a250c"/><stop offset="0.5" stop-color="#7a431a"/><stop offset="1" stop-color="#3c1e09"/>
    </linearGradient>
'''

STITCH = 'stroke="#f0cf8a" stroke-width="3" stroke-dasharray="9 7" stroke-linecap="round" fill="none"'
OUT = 'stroke="#24120a" stroke-width="5" stroke-linejoin="round"'

def tex(d, extra_attr=''):
    """leather grain + wear + stain over a shape path"""
    return (f'<path d="{d}" fill="#000" filter="url(#leather)" opacity="0.32"/>\n'
            f'<path d="{d}" fill="#000" filter="url(#wear)" opacity="0.5"/>\n'
            f'<path d="{d}" fill="#000" filter="url(#scuff)" opacity="0.16"/>\n')

BODY = "M104 170 Q100 132 142 128 L370 128 Q412 132 408 170 L424 410 Q428 462 380 466 L132 466 Q84 462 88 410 Z"
FLAP = "M96 150 Q94 106 140 104 L372 104 Q418 106 416 150 L420 250 Q256 330 92 250 Z"
LPOUCH = "M92 300 Q40 304 40 352 L44 410 Q46 442 88 444 L96 444 L96 300 Z"
RPOUCH = "M420 300 Q472 304 472 352 L468 410 Q466 442 424 444 L416 444 L416 300 Z"
POCKET = "M140 330 L372 330 Q392 332 392 352 L396 430 Q396 450 376 450 L136 450 Q116 450 116 430 L120 352 Q120 332 140 330 Z"

bag = ''
# drop shadow
bag += f'<path d="{BODY}" fill="#000" opacity="0.6" filter="url(#shadow)" transform="translate(14 22)"/>\n'
# top carry handle
bag += ('<path d="M196 112 Q196 40 256 40 Q316 40 316 112" fill="none" stroke="#24120a" stroke-width="30" stroke-linecap="round"/>\n'
        '<path d="M196 112 Q196 40 256 40 Q316 40 316 112" fill="none" stroke="url(#strap)" stroke-width="21" stroke-linecap="round"/>\n'
        '<path d="M205 100 Q206 54 256 52 Q306 54 307 100" fill="none" stroke="#c98a40" stroke-width="3" opacity="0.7" stroke-linecap="round"/>\n')
# side pouches
for d in (LPOUCH, RPOUCH):
    bag += f'<path d="{d}" fill="url(#bagside)" {OUT}/>\n' + tex(d)
bag += ('<path d="M52 330 Q60 322 90 322 M52 372 Q60 364 90 364" stroke="#d9a935" stroke-width="0" fill="none"/>\n'
        f'<path d="M72 322 L72 430" {STITCH} opacity="0.8"/><path d="M440 322 L440 430" {STITCH} opacity="0.8"/>\n')
# main body
bag += f'<path d="{BODY}" fill="url(#bagbody)" {OUT}/>\n' + tex(BODY)
# front pocket
bag += f'<path d="{POCKET}" fill="url(#bagbody)" {OUT}/>\n' + tex(POCKET)
bag += '<path d="M132 346 Q256 366 380 346" fill="none" stroke="#24120a" stroke-width="4" opacity="0.5"/>\n'
bag += f'<path d="M136 440 L376 440 M126 358 L126 424 M386 358 L386 424" {STITCH} opacity="0.75"/>\n'
# flap
bag += f'<path d="{FLAP}" fill="url(#bagflap)" {OUT}/>\n' + tex(FLAP)
bag += '<path d="M104 130 Q108 114 140 112 L372 112 Q404 114 408 130" fill="none" stroke="#ffd9a0" stroke-width="4" opacity="0.4" stroke-linecap="round"/>\n'
bag += f'<path d="M112 140 L112 244 Q256 314 400 244 L400 140" {STITCH} opacity="0.9"/>\n'
# flap shadow onto the body
bag += '<path d="M92 250 Q256 330 420 250 L420 270 Q256 352 92 270 Z" fill="#000" opacity="0.28" filter="url(#shadow)"/>\n'
bag += f'<path d="{FLAP}" fill="url(#bagflap)" {OUT}/>\n' + tex(FLAP)
bag += f'<path d="M112 140 L112 244 Q256 314 400 244 L400 140" {STITCH} opacity="0.9"/>\n'
# centre strap and gold buckle
bag += ('<path d="M232 292 L280 292 L284 362 L228 362 Z" fill="url(#strap)" stroke="#24120a" stroke-width="5" stroke-linejoin="round"/>\n'
        '<path d="M243 300 L243 352 M269 300 L269 352" stroke="#f0cf8a" stroke-width="2.5" stroke-dasharray="7 6" opacity="0.8"/>\n'
        '<rect x="222" y="330" width="68" height="52" rx="9" fill="url(#gold)" stroke="#24120a" stroke-width="5"/>\n'
        '<rect x="236" y="342" width="40" height="28" rx="4" fill="#3a1d09" stroke="#24120a" stroke-width="3"/>\n'
        '<path d="M229 336 L283 336" stroke="#fff3c4" stroke-width="3" opacity="0.7" stroke-linecap="round"/>\n'
        '<rect x="251" y="338" width="10" height="36" rx="3" fill="url(#gold)" stroke="#24120a" stroke-width="3"/>\n')
# rivets
for (cx, cy) in ((112, 160), (400, 160), (68, 312), (444, 312)):
    bag += (f'<circle cx="{cx}" cy="{cy}" r="9" fill="url(#gold)" stroke="#24120a" stroke-width="3.5"/>'
            f'<circle cx="{cx-3}" cy="{cy-3}" r="3" fill="#fff3c4" opacity="0.85"/>\n')

eyes = '''
      <ellipse cx="206" cy="196" rx="34" ry="41" fill="url(#eyew)" stroke="#24120a" stroke-width="5"/>
      <ellipse cx="306" cy="196" rx="34" ry="41" fill="url(#eyew)" stroke="#24120a" stroke-width="5"/>
      <circle cx="214" cy="205" r="16" fill="url(#iris)"/><circle cx="314" cy="205" r="16" fill="url(#iris)"/>
      <g fill="none" stroke-linecap="round" filter="url(#fuzz)">
        <path d="M168 142 Q200 118 238 136 M274 136 Q312 118 344 142" stroke="#1a0a03" stroke-width="18" opacity="0.5" transform="translate(0 3)"/>
        <path d="M168 142 Q200 118 238 136 M274 136 Q312 118 344 142" stroke="#1a0a03" stroke-width="17"/>
        <path d="M168 142 Q200 118 238 136 M274 136 Q312 118 344 142" stroke="#a87a42" stroke-width="10"/>
        <path d="M168 142 Q200 118 238 136 M274 136 Q312 118 344 142" stroke="#d9b077" stroke-width="3.5" transform="translate(0 -2.2)" opacity="0.8"/>
      </g>
      <circle cx="221" cy="196" r="6" fill="#fff"/><circle cx="321" cy="196" r="6" fill="#fff"/>
'''

svg = head + extra + '''
  </defs>

  <g clip-path="url(#sq)">
    <rect width="512" height="512" fill="url(#bg)"/>
    <rect width="512" height="512" filter="url(#mottle)" opacity="0.55"/>
    <g transform="translate(4 10) scale(0.96) rotate(-7 256 256)">
      <g filter="url(#rough)">
''' + bag + '''      </g>
''' + eyes + '''    </g>

    ''' + tail
open(os.path.join(ROOT, 'icon', 'BagBuddy_icon.svg'), 'w').write(svg)

# the portrait: the bag at 76%, without the square border
portrait = svg.replace('<g transform="translate(4 10) scale(0.96) rotate(-7 256 256)">',
                       '<g transform="translate(256 256) scale(0.76) translate(-256 -262)">'
                       '<g transform="translate(4 10) scale(0.96) rotate(-7 256 256)">')
grain = portrait.index('<!-- grain over everything -->')
portrait = portrait[:grain].rstrip()
assert portrait.endswith('</g>')
portrait += '</g>\n\n    ' + svg[svg.index('<!-- grain over everything -->'):svg.index('<!-- dark WoW-style icon border -->')] + '</svg>\n'
open(os.path.join(ROOT, 'icon', 'BagBuddy_portrait.svg'), 'w').write(portrait)
