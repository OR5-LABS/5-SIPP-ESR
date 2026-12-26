#!/usr/bin/env bash
# elab.sh <rtl dir> <out.il> [SECURE]   core + harness -> RTLIL
set -euo pipefail
R=$(realpath "$1"); O=$2; H=$(cd "$(dirname "$0")" && pwd); D=""; [ "${3:-0}" = 1 ] && D="-D FV_SECURE"
yosys -q -p "read_slang --single-unit --allow-use-before-declare --top fcore -D RISCV_FORMAL -D RISCV_FORMAL_ALTOPS -D FORMAL_SLANG -D SYNTHESIS $D -I $R/common -I $R \
  $R/common/five_sipp_esr_pkg.sv $(ls $R/common/*.sv | grep -v -e _pkg -e _ecc | tr '\n' ' ') $R/five_sipp_esr_trigger.sv $R/five_sipp_esr_core.sv $H/fcore.sv; \
  hierarchy -check -top fcore; proc; flatten; opt -full; memory -nomap; opt -full; check; stat; write_rtlil $O"
