"""Make the NgcFinances textures from the NgcFarm logo: python tools/make_icon.py <NgcFarm>/curseforge/logo.png [preview.png]
Media/finances.tga (64 px: Modules list icon) and Media/finances_logo.tga (128 px: window and page header) =
the original logo (paw, gold ring) with a small pile of gold coins in the bottom-right corner, overlapping
the ring like the Mailer envelope and the Destroyer X. Transparent background, 32-bit TGA (what WoW reads)."""
import pathlib
import sys
from PIL import Image, ImageDraw

src = Image.open(sys.argv[1]).convert('RGBA')
S = 512
base = src.resize((S, S), Image.LANCZOS)

DARK = (18, 18, 20, 255)
RIM = (150, 92, 18, 255)
FACE = (255, 196, 54, 255)
SHINE = (255, 236, 150, 255)
EDGE = (205, 140, 30, 255)

layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(layer)
# coin geometry: flat coins (ellipses) stacked, a second smaller stack behind, one standing coin in front
W, Hh, T = 150, 56, 30           # flat coin width, face height, thickness step
right, bottom = S - 16, S - 50
stacks = [  # (centre x, base y, coins)
    (right - 200, bottom - 26, 2),
    (right - 110, bottom - 10, 4),
]
standing = (right - 62, bottom - 74, 70)   # centre x, centre y, radius


def flat_coin(dr, cx, cy, outline=0, colour=None):
    box = (cx - W / 2 - outline, cy - Hh / 2 - outline, cx + W / 2 + outline, cy + Hh / 2 + outline)
    if colour:
        dr.ellipse(box, fill=colour)
        return
    # side (thickness) then the face
    dr.rectangle((cx - W / 2, cy, cx + W / 2, cy + T * .55), fill=EDGE)
    dr.ellipse((cx - W / 2, cy - Hh / 2 + T * .55, cx + W / 2, cy + Hh / 2 + T * .55), fill=RIM)
    dr.ellipse((cx - W / 2, cy - Hh / 2, cx + W / 2, cy + Hh / 2), fill=FACE)
    dr.ellipse((cx - W / 2 + 18, cy - Hh / 2 + 8, cx + W / 2 - 18, cy + Hh / 2 - 8), outline=RIM, width=6)


# dark outline first: every coin shape grown by 14 px, so the pile reads on the gold ring
O = 14
for cx, by, n in stacks:
    for i in range(n):
        cy = by - i * T
        d.ellipse((cx - W / 2 - O, cy - Hh / 2 - O, cx + W / 2 + O, cy + Hh / 2 + T * .55 + O), fill=DARK)
        d.rectangle((cx - W / 2 - O, cy, cx + W / 2 + O, cy + T * .55 + O), fill=DARK)
sx, sy, sr = standing
d.ellipse((sx - sr - O, sy - sr - O, sx + sr + O, sy + sr + O), fill=DARK)
# coins, back to front
for cx, by, n in stacks:
    for i in range(n):
        flat_coin(d, cx, by - i * T)
d.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=RIM)
d.ellipse((sx - sr + 9, sy - sr + 9, sx + sr - 9, sy + sr - 9), fill=FACE)
d.ellipse((sx - sr + 24, sy - sr + 24, sx + sr - 24, sy + sr - 24), outline=RIM, width=7)
d.arc((sx - sr + 16, sy - sr + 16, sx + sr - 16, sy + sr - 16), start=200, end=290, fill=SHINE, width=9)
base.alpha_composite(layer)

ROOT = pathlib.Path(__file__).resolve().parent.parent
(ROOT / 'Media').mkdir(exist_ok=True)
for size, out in ((64, 'finances.tga'), (128, 'finances_logo.tga')):
    base.resize((size, size), Image.LANCZOS).save(ROOT / 'Media' / out)
if len(sys.argv) > 2:        # preview sheet (16, 32, 64, 128 px on the NgcFarm background)
    sheet = Image.new('RGBA', (16 + 32 + 64 + 128 + 50, 140), (14, 14, 15, 255))
    x = 10
    for size in (16, 32, 64, 128):
        sheet.alpha_composite(base.resize((size, size), Image.LANCZOS), (x, 6))
        x += size + 10
    sheet.save(sys.argv[2])
