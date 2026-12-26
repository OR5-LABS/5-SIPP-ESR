#!/usr/bin/env bash
# cov.sh <rtl dir> <work dir (ext4)> <SECURE 0|1> <directory with ELFs>...
# Line and toggle coverage of the RTL, merged over all given ELFs (certification tests and,
# with a tohost symbol, lockstep programs). Prints totals per file and lists uncovered lines.
set -uo pipefail
R=$1 W=$2 S=$3; shift 3; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$W/dat"
[ -x "$W/obj/vtop" ] || bash "$H/tb/build.sh" "$R" "$W" "$S" --coverage-line --coverage-toggle || exit 1
NM=${NM:-nm}; export NM W
run(){ t=$($NM "$1" 2>/dev/null | awk '$3=="tohost"{print $1}'); f=$W/dat/$(echo "$1" | md5sum | cut -c1-12).dat
  [ -s "$f" ] || (ulimit -t 600; "$W/obj/vtop" "$1" +max=2000000 ${t:+"+tohost=$t"} "+cov=$f" > /dev/null 2>&1); }
export -f run
find "$@" -name '*.elf' | sort | xargs -P "${J:-1}" -I{} bash -c 'run {}'
find "$W/dat" -name '*.dat' -size +0 > "$W/list"; echo "programs: $(wc -l < "$W/list")"
xargs verilator_coverage --write "$W/all.dat" < "$W/list" > /dev/null
python3 - "$W/all.dat" <<'P'
import re, sys, collections
tot = collections.defaultdict(lambda: [0, 0]); miss = collections.defaultdict(set)
for l in open(sys.argv[1], errors="replace"):
    m = re.match(r"C '(.*)' (\d+)$", l)
    if not m: continue
    k = dict(x.split("\x02", 1) for x in m[1].split("\x01") if "\x02" in x)
    f = k.get("f", "").split("/")[-1]; page = k.get("page", "")
    if not f.startswith("five_sipp"): continue
    kind = "toggle" if "toggle" in page else "line"
    for key in ((f, kind), ("TOTAL", kind)):
        tot[key][1] += 1; tot[key][0] += int(m[2]) > 0
    if kind == "line" and int(m[2]) == 0: miss[f].add(int(k.get("l", 0)))
for (f, k), (a, b) in sorted(tot.items()): print(f"{f:34} {k:7} {a:6}/{b:<6} {100*a/b:5.1f}%")
for f, s in sorted(miss.items()): print(f"uncovered lines, {f}:", " ".join(map(str, sorted(s))))
P
