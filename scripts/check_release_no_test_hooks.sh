#!/bin/bash
# Gate 1 release safety check: no destructive selftest/test-toast/auto-close hook
# literals may remain in the Release executable.
# Usage: scripts/check_release_no_test_hooks.sh [path-to-release-binary]
set -uo pipefail
cd "$(dirname "$0")/.."
BIN="${1:-build/FramePick.app/Contents/MacOS/FramePick}"
if [ ! -x "$BIN" ]; then
  echo "FAIL: release executable not found: $BIN (run ./scripts/build_app.sh first)" >&2
  exit 2
fi
PATTERNS=("YUZE_AUTOTEST" "YUZE_TEST_TOAST" "YUZE_AUTO_CLOSE")
rc=0
BUNDLE="${BIN%/Contents/MacOS/*}"
MACHOS=()
if [ "$BUNDLE" != "$BIN" ] && [ -d "$BUNDLE" ]; then
  while IFS= read -r f; do
    if file -b "$f" 2>/dev/null | grep -q 'Mach-O'; then MACHOS+=("$f"); fi
  done < <(find "$BUNDLE" -type f -print)
else
  MACHOS=("$BIN")
fi
[ "${#MACHOS[@]}" -gt 0 ] || MACHOS=("$BIN")
for pat in "${PATTERNS[@]}"; do
  bad=0
  for m in "${MACHOS[@]}"; do
    hits=$(strings -a "$m" | grep -F "$pat" | head -5 || true)
    if [ -n "$hits" ]; then
      echo "FAIL: Mach-O still contains $pat: $m"
      printf '%s\n' "$hits" | sed 's/^/  /'
      bad=1; rc=1
    fi
  done
  if [ "$bad" -eq 0 ]; then echo "PASS: no $pat literal in any of ${#MACHOS[@]} Mach-O file(s)"; fi
done
# Swift short string literals (<=15 bytes) can be immediate values and escape `strings`;
# the selftest entry symbol must also be absent from Release.
if nm -gU "$BIN" 2>/dev/null | grep -q 'maybeRunSelfTest'; then
  echo "FAIL: release executable still exports maybeRunSelfTest selftest symbol"
  rc=1
else
  echo "PASS: no selftest entry symbol in release executable"
fi
# Gate 5A: no YUZE_* string may remain in the Release bundle, neither in Mach-O
# files nor in Info.plist/README/embedded resources. (No allowlist entries.)
for m in "${MACHOS[@]}"; do
  hits=$(strings -a "$m" | grep -E 'YUZE_[A-Za-z0-9_]+' | head -5 || true)
  if [ -n "$hits" ]; then echo "FAIL: YUZE_* string in Mach-O: $m"; printf '%s\n' "$hits" | sed 's/^/  /'; rc=1; fi
done
if [ -d "$BUNDLE" ]; then
  while IFS= read -r f; do
    if ! file -b "$f" 2>/dev/null | grep -q 'Mach-O'; then
      hits=$(strings -a "$f" 2>/dev/null | grep -E 'YUZE_[A-Za-z0-9_]+' | head -3 || true)
      if [ -n "$hits" ]; then echo "FAIL: YUZE_* string in resource: $f"; printf '%s\n' "$hits" | sed 's/^/  /'; rc=1; fi
    fi
  done < <(find "$BUNDLE" -type f -print)
fi
if [ "$rc" -eq 0 ]; then
  "$(command -v python3)" scripts/check_release_yuze_whitelist.py "$BIN" || rc=1
fi
exit $rc
