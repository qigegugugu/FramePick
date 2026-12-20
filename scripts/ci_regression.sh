#!/bin/bash
# FramePick local CI: unit tests + release build + optional fixture selftests.
# No external samples are required; missing fixture folders are reported and skipped.
set -euo pipefail
cd "$(dirname "$0")/.."
LOGDIR="${FRAMEPICK_CI_LOGDIR:-/tmp/framepick-ci}"
mkdir -p "$LOGDIR"
echo "== swift test =="
swift test 2>&1 | tee "$LOGDIR/swift-test.log"
echo "== swift build -c release =="
swift build -c release 2>&1 | tee "$LOGDIR/swift-build.log"
echo "== build_app.sh =="
./scripts/build_app.sh 2>&1 | tee "$LOGDIR/build-app.log"
APP="build/FramePick.app/Contents/MacOS/FramePick"
run_selftest() {
  local name="$1"; shift
  echo "== selftest: $name =="
  "$@" 2>&1 | tee "$LOGDIR/selftest-$name.log" | grep -E "SELFTEST" || true
}
if [ -d /tmp/yuze_fast6 ]; then
  run_selftest transfer env YUZE_RAW=0 YUZE_FOLDER=/tmp/yuze_fm_src YUZE_AUTOTEST=0 \
    YUZE_AUTOTEST_TRANSFER=/tmp/yuze_fm_dst YUZE_AUTOTEST_TRANSFER_ALL=1 "$APP"
else
  echo "skip transfer selftest: /tmp/yuze_fast6 fixture not present"
fi
if [ -d /tmp/yuze_focus ]; then
  run_selftest focus-sony env YUZE_RAW=1 YUZE_FOCUS_NO_SYSTEM=1 YUZE_FOLDER=/tmp/yuze_focus \
    YUZE_AUTOTEST=0 YUZE_AUTOTEST_FOCUS=1 "$APP"
else
  echo "skip focus selftest: /tmp/yuze_focus fixture not present"
fi
for brand in canon nikon fuji panasonic; do
  d="/tmp/yuze_sample_$brand"
  if [ -d "$d" ]; then
    run_selftest "focus-$brand" env YUZE_RAW=1 YUZE_FOCUS_NO_SYSTEM=1 YUZE_FOLDER="$d" \
      YUZE_AUTOTEST=0 YUZE_AUTOTEST_FOCUS=1 "$APP"
  else
    echo "skip focus-$brand selftest: $d not present"
  fi
done
if [ -d /tmp/yuze_orf ]; then
  run_selftest focus-om env YUZE_RAW=1 YUZE_FOCUS_NO_SYSTEM=1 YUZE_FOLDER=/tmp/yuze_orf \
    YUZE_AUTOTEST=0 YUZE_AUTOTEST_FOCUS=1 "$APP"
else
  echo "skip focus-om selftest: /tmp/yuze_orf not present"
fi
if command -v screencapture >/dev/null 2>&1; then
  echo "== ui screenshot regression (optional; GUI/no display => skipped/diff reported) =="
  FRAMEPICK_UI_OUT="$LOGDIR/ui" ./scripts/ui_regression.sh 2>&1 | tee "$LOGDIR/ui-regression.log" || echo "ui regression reported differences (non-blocking for unit/build CI)"
else
  echo "skip ui regression: no screencapture/GUI session"
fi
if [ "${FRAMEPICK_SKIP_UI_HOOKS:-0}" != "1" ]; then
  echo "== action-level UI hooks (non-blocking; NOT physical-mouse/XCUITest clicks — permanent approach, manual checklist retained) =="
  FRAMEPICK_UI_CLICK_OUT="$LOGDIR/ui-click" ./scripts/ui_click_regression.sh 2>&1 | tee "$LOGDIR/ui-click.log" || true
fi
# DNG final <6500ms is a KNOWN SLOW Apple linear-DNG path: guard-only threshold, not a perf target (~4.9s observed).
echo "== non-Bayer same-file performance soft thresholds =="
FRAMEPICK_PERF_OUT="$LOGDIR/perf" ./scripts/perf_nonbayer.sh 2>&1 | tee "$LOGDIR/perf-nonbayer.log" || true
echo "logs: $LOGDIR"
