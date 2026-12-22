#!/usr/bin/env python3
"""Compare a screenshot to its baseline (same metric as ui_regression.sh). Exit 0 if pass."""
import sys
from PIL import Image, ImageChops, ImageStat
a_path, b_path, threshold = sys.argv[1], sys.argv[2], float(sys.argv[3])
import os
channel_threshold = float(os.environ.get('FRAMEPICK_UI_CHANNEL_THRESHOLD', '22'))
a = Image.open(a_path).convert('RGB'); b = Image.open(b_path).convert('RGB')
a = a.resize((800, round(a.height * 800 / a.width)), Image.LANCZOS)
if a.size != b.size: b = b.resize(a.size, Image.LANCZOS)
st = ImageStat.Stat(ImageChops.difference(a, b)).mean
diff = sum(st) / 3.0
channel = max(st)
print(f'{diff:.2f} max_channel={channel:.2f}')
sys.exit(0 if diff <= threshold and channel <= channel_threshold else 1)
