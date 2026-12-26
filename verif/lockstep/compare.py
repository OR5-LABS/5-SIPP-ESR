#!/usr/bin/env python3
"""compare.py <rtl trace> <spike commit log>

Instruction-by-instruction comparison of architectural effects: PC, encoding, privilege,
destination register and value, store address, bytes and data. Spike does not log an
instruction that traps, so RTL lines flagged as trapping are matched implicitly: the next
retired PC must be the handler's. Reads of free-running or implementation-defined CSRs
are compared for everything except the value.
"""
import re, sys
SKIP = {0xB00, 0xB80, 0xF12, 0xF13, 0x344} | set(range(0xC00, 0xC20)) | set(range(0xC80, 0xCA0))
line = re.compile(r"core\s+0: (\d) 0x([0-9a-f]+) \(0x([0-9a-f]+)\)(.*)")
def spike(fn):
    for l in open(fn, errors="replace"):
        m = line.match(l)
        if not m: continue
        rest = m[4]
        r = re.search(r"\bx(\d+)\s+0x([0-9a-f]+)", rest)
        s = re.search(r"mem 0x([0-9a-f]+) 0x([0-9a-f]+)", rest)
        yield (int(m[2], 16) & 0xffffffff, int(m[3], 16), int(m[1]),
               (int(r[1]), int(r[2], 16) & 0xffffffff) if r else None,
               (int(s[1], 16) & 0xffffffff, len(s[2]) // 2, int(s[2], 16)) if s else None)
def rtl(fn):
    for l in open(fn):
        w = l.split()
        if int(w[3]): yield None; continue          # trapped
        rd = (int(w[5]), int(w[6], 16)) if int(w[5]) else None
        st = None
        if len(w) > 7:
            n = {1: 1, 3: 2, 15: 4}[int(w[8], 16)]
            st = (int(w[7], 16), n, int(w[9], 16) & ((1 << 8 * n) - 1))
        yield (int(w[0], 16), int(w[1], 16), int(w[2]), rd, st)
a, n, traps, hist = rtl(sys.argv[1]), 0, 0, []
started = False
for s in spike(sys.argv[2]):
    if not started:
        if s[0] < 0x80000000: continue               # Spike's boot ROM
        started = True
    r = next(a, "end")
    while r is None: traps += 1; r = next(a, "end")
    if r == "end":
        print(f"RTL trace ended after {n} instructions"); sys.exit(1)
    op = s[1]
    free = (op & 0x7f) == 0x73 and (op >> 20) in SKIP and (op >> 12) & 3
    ok = r[:3] == s[:3] and r[4] == s[4] and (r[3] == s[3] or (free and r[3] and s[3] and r[3][0] == s[3][0]))
    hist = hist[-5:] + [(r, s)]
    if not ok:
        print(f"MISMATCH at instruction {n}")
        for x, y in hist: print("  rtl  ", x and [hex(x[0]), hex(x[1]), *x[2:]], "\n  spike", [hex(y[0]), hex(y[1]), *y[2:]])
        sys.exit(1)
    n += 1
print(f"MATCH {n} instructions, {traps} traps")
