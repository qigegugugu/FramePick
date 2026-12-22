#!/usr/bin/env python3
"""Gate 2 all-YUZE release whitelist scan.

Reads allowed names from scripts/release_yuze_whitelist.txt.
- Active Swift source (outside #if DEBUG / FRAMEPICK_INTERNAL_TESTING sections)
  must contain only whitelisted YUZE_* string literals.
- Long literals visible in the Release Mach-O strings must be whitelisted.
All whitelist entries are read-only display/debug switches; destructive hooks
must never appear here.
"""
import os, re, subprocess, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
wl = {}
for line in open(os.path.join(root, 'scripts/release_yuze_whitelist.txt'), encoding='utf-8'):
    line = line.strip()
    if not line or line.startswith('#'): continue
    parts = line.split('|')
    if len(parts) != 3 or parts[1] not in ('yes', 'no'):
        print('FAIL: malformed whitelist line:', line); sys.exit(2)
    wl[parts[0]] = (parts[1], parts[2])
if any(readonly != 'yes' for readonly, _ in wl.values()):
    print('FAIL: release whitelist may contain read-only hooks only'); sys.exit(2)
active = set()
for name in sorted(os.listdir(os.path.join(root, 'Sources/FramePick'))):
    if not name.endswith('.swift'): continue
    stack = []
    for line in open(os.path.join(root, 'Sources/FramePick', name), encoding='utf-8'):
        st = line.strip()
        if st.startswith('#if '):
            stack.append(st[4:].strip())
        elif st.startswith('#endif'):
            if stack: stack.pop()
        # #else handling is not used for test gates in this project; keep condition stack conservative.
        if any('DEBUG' in c or 'FRAMEPICK_INTERNAL_TESTING' in c for c in stack):
            continue
        for m in re.finditer(r'"(YUZE_[A-Z0-9_]+)"', line):
            active.add(m.group(1))
bad = sorted(active - set(wl))
if bad:
    print('FAIL: non-whitelisted active YUZE hooks:', ', '.join(bad)); sys.exit(1)
print('PASS source active YUZE hooks (%d, all read-only):' % len(active))
for n in sorted(active):
    print('  %s — %s' % (n, wl[n][1]))
binpath = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, 'build/FramePick.app/Contents/MacOS/FramePick')
if os.path.exists(binpath):
    out = subprocess.run(['strings', '-a', binpath], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode('utf-8', 'ignore')
    bin_tokens = set(re.findall(r'YUZE_[A-Z0-9_]+', out))
    badbin = sorted(bin_tokens - set(wl))
    if badbin:
        print('FAIL: non-whitelisted YUZE strings in binary:', ', '.join(badbin)); sys.exit(1)
    print('PASS release binary YUZE strings (%d visible, all whitelisted)' % len(bin_tokens))
sys.exit(0)
