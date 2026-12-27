#!/usr/bin/env bash
# elab.sh <rtl dir> <out.il> [SECURE]   core + harness -> RTLIL
# CORE=esr5 (default): <rtl dir> is rtl/. CORE=esr3, em3, en3, es3 or es5: <rtl dir> is the repository root
# (rtl/, and shared/ where it exists) and a verification copy is made first, see cores/mkcopy.py.
set -euo pipefail
R=$(realpath "$1"); O=$2; H=$(cd "$(dirname "$0")" && pwd); D=""; [ "${3:-0}" = 1 ] && D="-D FV_SECURE"; [ "${COMPACT:-0}" = 1 ] && D="$D -D FV_COMPACT"; C=${CORE:-esr5}
if [ $C = esr5 ]; then I=$R/common; L="$I/five_sipp_esr_pkg.sv $(ls $I/*.sv | grep -v -e _pkg -e _ecc | tr '\n' ' ') $R/five_sipp_esr_trigger.sv $R/five_sipp_esr_core.sv $H/fcore.sv"
else
  V=$O.copy; python3 $H/cores/mkcopy.py $C $R $V
  case $C in
    esr3) I=$V/rtl/common; L="$I/three_sipp_esr_pkg.sv $(ls $I/*.sv | grep -v -e _pkg -e _ecc | tr '\n' ' ') $V/rtl/three_sipp_esr_core.sv";;
    em3)  I=$V/shared/three_sipp_esr/rtl; L="$(ls $I/three_sipp_esr_{pkg,regfile,immgen,rvc,csr}.sv | sort -r | tr '\n' ' ') $V/rtl/three_sipp_fetch.sv $V/rtl/three_sipp_div.sv $V/rtl/three_sipp_alu.sv $V/rtl/three_sipp_em_core.sv";;
    en3)  I=$V/shared/three_sipp_esr/rtl; L="$(ls $I/three_sipp_esr_{pkg,regfile,immgen,rvc,branch}.sv | sort -r | tr '\n' ' ') $V/rtl/three_sipp_fetch.sv $V/rtl/three_sipp_div.sv $V/rtl/three_sipp_alu.sv $V/rtl/three_sipp_en_core.sv";;
    es3)  I=$V/shared/three_sipp_esr/rtl; L="$(ls $I/three_sipp_esr_{pkg,regfile,immgen,rvc}.sv | sort -r | tr '\n' ' ') $V/rtl/three_sipp_fetch.sv $V/rtl/three_sipp_div.sv $V/rtl/three_sipp_alu.sv $V/rtl/three_sipp_es_core.sv";;
    es5)  I=$V/rtl/core; L="$I/five_sipp_es_pkg.sv $(ls $I/*.sv | grep -v -e _pkg -e _assertions | tr '\n' ' ')";;
  esac
  L="$L $H/cores/fcore_$C.sv"; R=$V/rtl
fi
yosys -q -p "read_slang --single-unit --allow-use-before-declare --top fcore -D RISCV_FORMAL -D RISCV_FORMAL_ALTOPS -D FORMAL_SLANG -D SYNTHESIS $D -I $I -I $R $L; \
  hierarchy -check -top fcore; proc; flatten; opt -full; memory -nomap; opt -full; check; write_rtlil $O"
