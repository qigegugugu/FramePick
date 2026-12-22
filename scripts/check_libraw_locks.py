#!/usr/bin/env python3
"""Gate 3A static lock audit for birdcull_raw.c.

Every function that calls libraw_init/open_file/unpack/dcraw_process/close must
hold g_libraw_mutex, or be a *_locked helper whose every caller holds it.
This is a source-level audit, not a proof of thread safety.
"""
import re, sys
path = sys.argv[1] if len(sys.argv) > 1 else 'Sources/CLibRaw/birdcull_raw.c'
lines = open(path, encoding='utf-8').read().splitlines()
funcs = {}
i = 0
while i < len(lines):
    line = lines[i].strip()
    m = re.match(r'^[A-Za-z_][A-Za-z0-9_ \t\*]*\s+([A-Za-z_][A-Za-z0-9_]*)\s*\([^;]*\)\s*\{$', line)
    if m:
        name = m.group(1); depth = 0; body = []; j = i
        while j < len(lines):
            s = lines[j]
            body.append(s)
            depth += s.count('{') - s.count('}')
            if depth == 0 and j >= i: break
            j += 1
        funcs[name] = '\n'.join(body); i = j
    i += 1
call_pat = re.compile(r'\b(libraw_(?:init|open_file|unpack(?:_thumb)?|dcraw_process|dcraw_make_mem_image|dcraw_clear_mem|close))\b')
helpers = {n: b for n, b in funcs.items() if n.endswith('_locked') and call_pat.search(b)}
bad = []
for name, body in funcs.items():
    if not call_pat.search(body): continue
    if 'pthread_mutex_lock(&g_libraw_mutex)' in body and 'pthread_mutex_unlock(&g_libraw_mutex)' in body:
        continue
    if name.endswith('_locked'):
        callers = [c for c, b in funcs.items() if c != name and re.search(r'\b' + re.escape(name) + r'\s*\(', b)]
        if callers and all('pthread_mutex_lock(&g_libraw_mutex)' in funcs[c] and 'pthread_mutex_unlock(&g_libraw_mutex)' in funcs[c] for c in callers):
            continue
        bad.append((name, 'locked helper but caller does not hold mutex: ' + ','.join(callers or ['<none>'])))
    else:
        bad.append((name, 'calls libraw_* without g_libraw_mutex lock/unlock'))
if bad:
    print('FAIL: unprotected LibRaw entry/helper(s):')
    for n, why in bad: print('  %s: %s' % (n, why))
    sys.exit(1)
print('PASS: every libraw_* call is under g_libraw_mutex or a verified *_locked helper (%d functions audited)' % len(funcs))
