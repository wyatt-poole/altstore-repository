#!/usr/bin/env python3
"""Draws the Planner app icon: a brick-red checkmark on a warm stone background.

Writes a 1024x1024 RGB PNG (no alpha, which iOS wants) into the asset catalog.
Run from apps/planner:  python3 scripts/make_icon.py
"""
from PIL import Image, ImageDraw

SIZE = 1024
STONE = (231, 228, 223)      # #e7e4df, same as the page background
STONE_DARK = (214, 208, 199) # slightly darker ring for a little depth
BRICK = (200, 55, 30)        # #c8371e accent

# Draw at 4x and scale down so the edges come out smooth.
S = 4
big = Image.new("RGB", (SIZE * S, SIZE * S), STONE)
d = ImageDraw.Draw(big)

def px(v):
    return int(v * S)

# Soft rounded "card" behind the checkmark.
pad = 190
d.rounded_rectangle([px(pad), px(pad), px(SIZE - pad), px(SIZE - pad)],
                    radius=px(120), fill=STONE_DARK)
inset = 214
d.rounded_rectangle([px(inset), px(inset), px(SIZE - inset), px(SIZE - inset)],
                    radius=px(100), fill=(244, 242, 238))

# The checkmark: two thick strokes with round caps.
points = [(330, 530), (460, 660), (700, 390)]
width = 92
d.line([(px(x), px(y)) for x, y in points], fill=BRICK, width=px(width), joint="curve")
for x, y in (points[0], points[-1]):
    r = width / 2
    d.ellipse([px(x - r), px(y - r), px(x + r), px(y + r)], fill=BRICK)

icon = big.resize((SIZE, SIZE), Image.LANCZOS)
icon.save("App/Assets.xcassets/AppIcon.appiconset/AppIcon.png", optimize=True)
print("wrote AppIcon.png")
