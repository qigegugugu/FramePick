#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.."
if [ -z "${FRAMEPICK_LIBRAW_STRESS_RAW:-}" ] || [ ! -f "${FRAMEPICK_LIBRAW_STRESS_RAW:-}" ]; then
  echo "SKIP: set FRAMEPICK_LIBRAW_STRESS_RAW to a CC0/redistributable RAW sample"; exit 0
fi
OUT=/tmp/framepick-libraw-c-check; mkdir -p "$OUT"
cc -O2 -pthread -I Sources/CLibRaw/include -I/opt/homebrew/include scripts/libraw_c_checks.c Sources/CLibRaw/birdcull_raw.c -L/opt/homebrew/opt/libraw/lib -lraw -o "$OUT/libraw_c_checks" || exit 1
"$OUT/libraw_c_checks" "$FRAMEPICK_LIBRAW_STRESS_RAW"
