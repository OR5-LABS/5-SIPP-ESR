#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions> [plant]
# 5-SIPP-ESR against Spike (linked as a library) with random programs, default and SECURE=1. With "plant":
# instead, one bug at a time in a copy of the RTL; each must be found. IMMEDIATE=0 only counts interrupts
# that are taken one instruction late, KNOWN=1 only counts the difference named in core.h.
# programs/*.S are for <work dir>/<configuration>/directed.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); export OBJCACHE=
one(){ # name, SECURE, RTL
  local L="$3/common/five_sipp_esr_pkg.sv $(ls $3/common/*.sv | grep -v -e _pkg -e _ecc | tr '\n' ' ') $3/five_sipp_esr_trigger.sv $3/five_sipp_esr_core.sv"
  bash "$H/build.sh" "$S" "$B" "$W/$1" "$H" "-GSECURE=$2 -I$3 -I$3/common $L" "-DSECURE=$2" && { echo "== $1"; "$W/$1/sim" $a $n $N; }; }
R=$(realpath "$H/../../rtl")
if [ "${7:-}" = plant ]; then python3 "$H/plant.py" "$R" "$W/rtl" | while read -r b c; do one $b $([ $c = s ] && echo 1 || echo 0) "$W/rtl/$b" 2>&1 < /dev/null | grep -aE '^==|^OK|DIFFERENCE seed' | head -2; done
else one default 0 "$R"; one secure 1 "$R"; fi
