#!/bin/bash
# Gate 3-0 test-only LibRaw stress runner. Never reads /Volumes or a default private path.
# Set FRAMEPICK_LIBRAW_STRESS_RAW to a redistributable RAW (e.g. CC0 raw.pixls.us sample).
set -uo pipefail
cd "$(dirname "$0")/.."
if [ -z "${FRAMEPICK_LIBRAW_STRESS_RAW:-}" ] || [ ! -f "${FRAMEPICK_LIBRAW_STRESS_RAW:-}" ]; then
  echo "SKIP: set FRAMEPICK_LIBRAW_STRESS_RAW to a CC0/redistributable RAW sample (not a private library folder)."
  echo "Example CC0 fixture: https://raw.pixls.us/data/Sony/ILCE-7S/DSC04126.ARW (sha256 a35ebb2fbec929daa5beb21d1ce5c15a8aac7b1a7a231455387f3df8a7442e07)"
  exit 0
fi
RAW="$FRAMEPICK_LIBRAW_STRESS_RAW"
OUT="${FRAMEPICK_LIBRAW_STRESS_OUT:-/tmp/framepick-libraw-stress}"
mkdir -p "$OUT"
THREADS="${FRAMEPICK_LIBRAW_STRESS_THREADS:-4}"
ITERATIONS="${FRAMEPICK_LIBRAW_STRESS_ITERATIONS:-1000}"
DECODE_EVERY="${FRAMEPICK_LIBRAW_STRESS_DECODE_EVERY:-100}"
SAN="${FRAMEPICK_LIBRAW_STRESS_SANITIZER:-}"
CFLAGS=(-O2 -g -pthread -I Sources/CLibRaw/include -I/opt/homebrew/include)
if [ "$SAN" = "address" ]; then CFLAGS+=(-fsanitize=address -fno-omit-frame-pointer); fi
if [ "$SAN" = "thread" ]; then CFLAGS+=(-fsanitize=thread -fno-omit-frame-pointer); fi
BIN="$OUT/libraw_stress${SAN:+_$SAN}"
cc "${CFLAGS[@]}" scripts/libraw_stress.c Sources/CLibRaw/birdcull_raw.c -L/opt/homebrew/opt/libraw/lib -lraw -o "$BIN" || { echo "compile failed"; exit 1; }
echo "RUN current $BIN"
"$BIN" --raw "$RAW" --threads "$THREADS" --iterations "$ITERATIONS" --decode-every "$DECODE_EVERY" | tee "$OUT/current.txt"
rc_current=${PIPESTATUS[0]}
echo "RUN serialized"
"$BIN" --raw "$RAW" --threads "$THREADS" --iterations "$ITERATIONS" --decode-every "$DECODE_EVERY" --serialized | tee "$OUT/serialized.txt"
rc_serial=${PIPESTATUS[0]}
echo "current_rc=$rc_current serialized_rc=$rc_serial"
exit $(( rc_current != 0 || rc_serial != 0 ))
