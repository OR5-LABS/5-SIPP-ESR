#!/usr/bin/env bash
# build.sh <rtl dir> <out dir (ext4)> [SECURE 0|1] [extra verilator args]
set -euo pipefail
R=$(realpath "$1"); O=$2; SEC=${3:-0}; shift; shift; shift || true; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"
verilator --cc --exe --build -j "${J:-1}" -O3 --assert -DRISCV_FORMAL -CFLAGS -O2 --top vtop -GSECURE="$SEC" -Wno-fatal -Wno-lint "$@" \
  -I$R/common -I$R --Mdir "$O/obj" -o vtop $R/common/five_sipp_esr_pkg.sv $(ls $R/common/*.sv | grep -v -e _pkg -e _ecc) \
  $R/five_sipp_esr_trigger.sv $R/five_sipp_esr_core.sv $H/vtop.sv $H/vtop.cpp > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
