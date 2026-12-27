#!/usr/bin/env bash
# div_reach.sh <core> <rtl or repo dir> <work dir> <SECURE> <depth> <"event expression"> : see fdiv.sv
set -euo pipefail
C=$1 R=$2 W=$3 S=$4 D=$5; export EV=$6; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$W"; W=$(realpath "$W")
printf '`define FV_D %s\n`define FV_EV (%s)\n' "$D" "$EV" > "$W/ev.sv"
python3 - "$H/elab.sh" "$W/elab_fdiv.sh" "$H" "$W" <<'P'
import sys
s=open(sys.argv[1]).read(); H,W=sys.argv[3:5]
for o,n in (("--top fcore ","--top fdiv "),("hierarchy -check -top fcore","hierarchy -check -top fdiv"),('H=$(cd "$(dirname "$0")" && pwd)',"H="+H),(" $L; ",f" {W}/ev.sv $L {H}/fdiv.sv; ")):
    assert s.count(o)==1,o; s=s.replace(o,n)
open(sys.argv[2],"w").write(s)
P
CORE=$C bash "$W/elab_fdiv.sh" "$R" "$W/m.il" "$S" > "$W/elab.log" 2>&1 || { tail -5 "$W/elab.log"; exit 1; }
cat > "$W/r.sby" <<X
[options]
mode cover
depth $((D+2))
[engines]
smtbmc ${SOLVER:-boolector}
[script]
read_rtlil $W/m.il
prep -top fdiv
X
cd "$W"; (ulimit -t 1800; sby -f r.sby > r.log 2>&1) || true
# a clocked cover is reported one step after the cycle in which it was true
echo "$C SECURE=$S depth $D: $(grep -oE 'Reached cover statement in step [0-9]+ at [^ ]*: C_[a-z_]*' r.log | sed 's/.*step \([0-9]*\) at .*: C_\(.*\)/\1 \2/' | awk '{printf "%s@%d ", $2, $1-1}') $(grep -oE 'DONE \([A-Z]+' r.log)"
