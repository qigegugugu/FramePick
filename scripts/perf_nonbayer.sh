#!/bin/bash
# Same-file non-Bayer performance check (RAF + linear DNG + Apple cache revisit).
# Stable local fixtures under /tmp/framepick_fixtures/{RAF,DNG}; missing files are
# skipped and reported. Soft thresholds: placeholder <300ms, RAF final <1200ms,
# DNG final <6500ms (KNOWN SLOW PATH — Apple linear DNG engine limit, guard-only;
# NOT a performance target; v0.37 same-file ~4.9s), cached Apple final <100ms.
# Never exits non-zero for perf WARN.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="${FRAMEPICK_PERF_OUT:-/tmp/framepick-perf}"
mkdir -p "$OUT"
APP="build/FramePick.app/Contents/MacOS/FramePick"
[ -x "$APP" ] || { echo "missing $APP; run build_app.sh first"; exit 1; }
RAF="/tmp/framepick_fixtures/RAF/DSCF0119.RAF"
DNG="/tmp/framepick_fixtures/DNG/DSC08640-Pano.dng"
measure() {
  local name="$1" file="$2" wait="$3"
  if [ ! -f "$file" ]; then echo "skip $name: fixture missing ($file)"; return; fi
  local d="$OUT/folder-$name"; rm -rf "$d"; mkdir -p "$d"; ln -s "$file" "$d/$(basename "$file")"
  pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true; sleep 0.3
  YUZE_TRACE=1 YUZE_GPU_TIMING=1 YUZE_FOLDER="$d" YUZE_RESIZE_WINDOW=1280x800 "$APP" >"$OUT/$name.log" 2>&1 &
  local pid=$!; sleep "$wait"; kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true
  echo "== $name $(shasum -a 256 "$file" | awk '{print $1}') =="
  grep "TIMING" "$OUT/$name.log" | head -5
}
measure RAF "$RAF" 4
measure DNG "$DNG" 8
# Cache revisit with two symlinks to the same RAF.
if [ -f "$RAF" ]; then
  d="$OUT/folder-revisit"; rm -rf "$d"; mkdir -p "$d"; ln -s "$RAF" "$d/a.RAF"; ln -s "$RAF" "$d/b.RAF"
  pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true; sleep 0.3
  YUZE_RAW=1 YUZE_GPU_TIMING=1 YUZE_FOLDER="$d" YUZE_RESIZE_WINDOW=1280x800 YUZE_AUTOTEST=0 YUZE_AUTOTEST_REVISIT=1 "$APP" 2>&1 | grep -E "TIMING (gpuCacheHit|placeholder|appleRender|apple final)|SELFTEST revisit" | tee "$OUT/revisit.log"
else
  echo "skip revisit: RAF fixture missing"
fi
PY="${FRAMEPICK_PYTHON:-$(command -v python3 || true)}"
[ -x "$PY" ] || exit 0
"$PY" - "$OUT" <<'PYEOF'
import glob, os, re, sys
out=sys.argv[1]; warn=0
for name,limits in [('RAF',{'placeholder':300,'apple final':1200}),('DNG',{'placeholder':300,'apple final':6500})]:  # DNG final=known slow path, guard-only
    p=os.path.join(out,name+'.log')
    if not os.path.exists(p): continue
    text=open(p,errors='ignore').read()
    for phase,limit in limits.items():
        m=re.search(rf'TIMING {phase} \S+ (\d+)ms',text)
        if not m: print(f'WARN {name} {phase}: not observed'); warn+=1; continue
        ms=int(m.group(1)); status='PASS' if ms<=limit else 'WARN'
        note=' (known slow path, guard-only)' if name=='DNG' and phase=='apple final' else ''
        print(f'{status} {name} {phase}={ms}ms limit={limit}ms{note}'); warn += status=='WARN'
p=os.path.join(out,'revisit.log')
if os.path.exists(p):
    text=open(p,errors='ignore').read()
    m=re.search(r'TIMING gpuCacheHit.*?TIMING apple final \S+ (\d+)ms',text,re.S)
    if m:
        ms=int(m.group(1)); status='PASS' if ms<100 else 'WARN'
        print(f'{status} Apple cache-hit final={ms}ms limit=100ms'); warn += status=='WARN'
    else: print('WARN Apple cache-hit: not observed'); warn+=1
print('perf soft warnings:',warn)
PYEOF
