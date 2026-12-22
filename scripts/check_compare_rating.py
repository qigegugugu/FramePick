#!/usr/bin/env python3
"""Pillow spot-check for p1-compare-rating-states.png.

Card star row regions are expressed as normalized rectangles (fixture: 1280x800 window,
3x2 compare grid, cards rated 0..5 left-to-right/top-to-bottom).
Requires the ratingEmpty #4A5260 on card 0 and forbids rating.amber #E5B04C there;
cards 1..5 must show amber-filled stars. Missing fixture -> explicit skip.
"""
import sys
from PIL import Image

path = sys.argv[1] if len(sys.argv) > 1 else "/tmp/framepick-ui-round/p1-compare-rating-states.png"
try:
    im = Image.open(path).convert("RGB")
except FileNotFoundError:
    print(f"SKIP no screenshot: {path}")
    sys.exit(0)
w, h = im.size
# Star rows in the 3x2 compare grid (card bottom-right caption row).
cols = [(0.35, 0.46), (0.615, 0.73), (0.88, 0.997)]
rows = [(0.456, 0.506), (0.775, 0.85)]

def count(near, tol):
    n = 0
    for x0, x1 in cols:
        pass
    return n

def count_rect(rect, target, tol):
    n = 0
    x0, x1 = int(rect[0] * w), int(rect[1] * w)
    y0, y1 = int(rect[2] * h), int(rect[3] * h)
    for y in range(y0, y1):
        for x in range(x0, x1):
            p = im.getpixel((x, y))
            if all(abs(a - b) <= tol for a, b in zip(p, target)):
                n += 1
    return n

amber = (229, 176, 76)
gray = (74, 82, 96)
failed = False
for i, (yr, xr) in enumerate((r, c) for r in rows for c in cols):
    rect = (xr[0], xr[1], yr[0], yr[1])
    a = count_rect(rect, amber, 45)
    g = count_rect(rect, gray, 20)
    ok = (a == 0 and g >= 100) if i == 0 else (a > 0)
    print(f"card {i}: amber_px={a} gray_px={g} {'PASS' if ok else 'FAIL'}")
    failed |= not ok
if failed:
    sys.exit(1)
print("compare rating colors PASS")
