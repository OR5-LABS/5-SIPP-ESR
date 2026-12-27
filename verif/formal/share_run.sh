#!/usr/bin/env bash
# share_run.sh <em|en|es> <core repository> <work dir>
# Proves the shared units of the compact configuration (share.sv) by k-induction, then plants one
# bug at a time in a copy of the core and expects a counterexample from reset for each.
set -uo pipefail
n=$1; R=$(realpath "$2"); W=$(mkdir -p "$3" && realpath "$3"); H=$(cd "$(dirname "$0")" && pwd)
I=$R/shared/three_sipp_esr/rtl; [ -d "$I" ] || { echo "no $I"; exit 1; }
case $n in em) D="SH_AMO SH_DOT8";; en) D=SH_AMO;; es) D="SH_CAP SH_BDOT";; *) exit 1;; esac
{ printf '`define CORE three_sipp_%s_core\n`define CMP 1\n' $n; for d in $D; do echo "\`define $d"; done; } > "$W/defs.sv"
run(){ # name, mode, depth, core file
  printf '[options]\nmode %s\ndepth %s\n[engines]\nsmtbmc %s\n[script]\nread_slang --single-unit --allow-use-before-declare --top share -D SYNTHESIS -I %s -I %s %s\nprep -flatten -top share\n' \
    $2 $3 "${SOLVER:-boolector}" "$R/rtl" "$I" "$W/defs.sv $(ls $I/three_sipp_esr_{pkg,regfile,immgen,rvc,csr}.sv | tr '\n' ' ') $R/rtl/three_sipp_fetch.sv $R/rtl/three_sipp_div.sv $R/rtl/three_sipp_alu.sv $4 $H/share.sv" > "$W/$1.sby"
  (cd "$W"; ulimit -t "${T:-900}"; sby -f $1.sby > $1.log 2>&1)
  echo "$1: $(grep -oE 'DONE \([A-Z]+' "$W/$1.log" | cut -c7-) $(grep -oE 'successful proof by k-induction|step [0-9]+$' "$W/$1.log" | sort -u | tr '\n' ' ')"; }
C=$R/rtl/three_sipp_${n}_core.sv
run proof prove 4 "$C"
bug(){ python3 - "$C" "$W/$1.sv" "$2" "$3" <<'P' && run $1 bmc 12 "$W/$1.sv"
import sys
s=open(sys.argv[1]).read(); assert s.count(sys.argv[3])==1,(s.count(sys.argv[3]),sys.argv[3]); open(sys.argv[2],'w').write(s.replace(sys.argv[3],sys.argv[4]))
P
}
case $n in
em) bug bug_atomic '(amo_lt ^ w_amo_f5[2])' '(amo_lt)'; bug bug_product 'm = $signed(wa[8*gi +: 8]) * $signed(wb[8*gi +: 8])' 'm = $signed(wa[8*gi +: 8]) * $signed(wa[8*gi +: 8])';;
en) bug bug_atomic '(amo_lt ^ w_amo_f5[2])' '(amo_lt)';;
es) bug bug_check 'CHK_SHARE ? in_bounds' 'CHK_SHARE ? lo_ok'; bug bug_product 'm <= $signed(wa[8*gi +: 8]) * $signed(wb[8*gi +: 8])' 'm <= $signed(wa[8*gi +: 8]) * $signed(wa[8*gi +: 8])';;
esac
