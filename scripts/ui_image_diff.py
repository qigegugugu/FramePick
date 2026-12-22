#!/usr/bin/env python3
"""Compare a screenshot to its baseline (same metric as ui_regression.sh). Exit 0 if pass."""
import sys
from PIL import Image, ImageChops, ImageStat
a_path, b_path, threshold = sys.argv[1], sys.argv[2], float(sys.argv[3])
a = Image.open(a_path).convert('RGB'); b = Image.open(b_path).convert('RGB')
a = a.resize((800, round(a.height * 800 / a.width)), Image.LANCZOS)
if a.size != b.size: b = b.resize(a.size, Image.LANCZOS)
diff = sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3.0
print(f'{diff:.2f}')
sys.exit(0 if diff <= threshold else 1)
