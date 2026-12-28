#!/usr/bin/env python3
"""The app icon: a cartridge file with pixel cracks through it."""
import pathlib
from PIL import Image, ImageDraw

N, CELL = 32, 32                      # a 32 x 32 pixel-art grid, scaled to 1024
BACK, AMBER, SHADE = (13, 15, 18), (255, 176, 51), (122, 84, 28)

im = Image.new("RGB", (N, N), BACK)
d = ImageDraw.Draw(im)
body = [(7, 5), (20, 5), (25, 10), (25, 26), (7, 26)]
d.polygon([(x + 1, y + 1) for x, y in body], fill=SHADE)     # drop shadow
d.polygon(body, fill=AMBER)


def crack(points):
    """Staircase line: whole pixels only, no smoothing."""
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        x, y = x0, y0
        d.point((x, y), fill=BACK)
        while (x, y) != (x1, y1):
            if x != x1 and (y == y1 or abs(x1 - x) >= abs(y1 - y)):
                x += 1 if x1 > x else -1
            else:
                y += 1 if y1 > y else -1
            d.point((x, y), fill=BACK)


# the main break, top edge to bottom edge, two pixels wide at its widest
main = [(15, 4), (15, 8), (18, 11), (14, 15), (17, 18), (13, 22), (14, 27)]
crack(main)
crack([(x + 1, y) for x, y in main[:4]])
crack([(18, 11), (21, 12), (22, 14), (26, 15)])              # branch out the right side
crack([(14, 15), (11, 14), (10, 12), (6, 11)])               # branch out the left side
crack([(17, 18), (20, 20), (20, 22)])
crack([(13, 22), (10, 23), (9, 25)])
for chip in [(19, 16), (11, 18), (22, 24), (10, 8)]:         # loose pixels
    d.point(chip, fill=BACK)

out = pathlib.Path(__file__).resolve().parents[1] / "Assets.xcassets/AppIcon.appiconset/icon.png"
im.resize((N * CELL, N * CELL), Image.NEAREST).save(out)
