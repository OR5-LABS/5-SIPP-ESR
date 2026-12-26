#!/usr/bin/env bash
# build.sh <rtl dir> <out dir (ext4)> [SECURE 0|1] [extra verilator args]
# CORE selects the core: five_sipp_esr (default) or a wrapper in tb/cores/, e.g. three_sipp_esr
set -euo pipefail
R=$(realpath "$1"); O=$2; SEC=${3:-0}; shift; shift; shift || true; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"; C=${CORE:-five_sipp_esr}
TOP=$H/vtop.sv; [ $C = five_sipp_esr ] || TOP=$H/cores/$C.sv; X=""; [ -f $R/${C}_trigger.sv ] && X=$R/${C}_trigger.sv
verilator --cc --exe --build -j "${J:-1}" -O3 --assert -DRISCV_FORMAL -CFLAGS -O2 --top vtop -GSECURE="$SEC" -Wno-fatal -Wno-lint "$@" \
  -I$R/common -I$R --Mdir "$O/obj" -o vtop $R/common/${C}_pkg.sv $(ls $R/common/*.sv | grep -v -e _pkg -e _ecc) \
  $X $R/${C}_core.sv $TOP $H/vtop.cpp > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
