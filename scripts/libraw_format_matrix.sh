#!/bin/bash
# Gate 3B format-matrix runner (test-only). Only reads files under an explicit fixture
# directory. Missing format fixtures are printed as SKIP; no private /Volumes defaults.
set -uo pipefail
cd "$(dirname "$0")/.."
DIR="${FRAMEPICK_FORMAT_MATRIX_DIR:-/tmp/framepick-format-matrix}"
CASES=(bayer_sony_a7s.arw portrait_flip56.arw xtrans.raf linear.dng nonjpeg_preview.raw missing_preview.raw nonstandard_pitch.raw canon.cr3 nikon.nef om.orf panasonic.rw2)
FOUND=()
for c in "${CASES[@]}"; do
  if [ -f "$DIR/$c" ]; then FOUND+=("$c" "$DIR/$c"); else echo "SKIP $c (fixture missing; see docs/Gate3B-格式矩阵与支持矩阵.md)"; fi
done
if [ "${#FOUND[@]}" -eq 0 ]; then echo "SKIP format matrix: no fixtures in $DIR"; exit 0; fi
OUT=/tmp/framepick-format-matrix; mkdir -p "$OUT"
cc -O2 -pthread -I Sources/CLibRaw/include -I/opt/homebrew/include scripts/libraw_format_matrix.c Sources/CLibRaw/birdcull_raw.c -L/opt/homebrew/opt/libraw/lib -lraw -o "$OUT/matrix" || exit 1
"$OUT/matrix" "${FOUND[@]}"
