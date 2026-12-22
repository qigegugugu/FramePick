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
for pat in "${PATTERNS[@]}"; do
  hits=$(strings -a "$BIN" | grep -F "$pat" | head -5 || true)
  if [ -n "$hits" ]; then
    echo "FAIL: release executable still contains $pat:"
    printf '%s\n' "$hits" | sed 's/^/  /'
    rc=1
  else
    echo "PASS: no $pat literal in release executable"
  fi
done
# Swift short string literals (<=15 bytes) can be immediate values and escape `strings`;
# the selftest entry symbol must also be absent from Release.
if nm -gU "$BIN" 2>/dev/null | grep -q 'maybeRunSelfTest'; then
  echo "FAIL: release executable still exports maybeRunSelfTest selftest symbol"
  rc=1
else
  echo "PASS: no selftest entry symbol in release executable"
fi
exit $rc
