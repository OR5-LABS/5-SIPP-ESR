#!/usr/bin/env bash
# pmp_run.sh <rtl dir> <work dir (ext4)> <cover|bmc|prove> [depth]
# Checks pmp_props.sv. cover: every case can happen, and how soon. bmc: no violation within
# <depth> cycles of reset. prove: k-induction, a proof for any number of cycles if it passes.
# Needs yosys (built-in slang), sby and the solver on PATH.
set -euo pipefail
R=$(realpath "$1"); W=$2; M=$3; D=${4:-14}; H=$(cd "$(dirname "$0")" && pwd); C=$R/common; mkdir -p "$W"
cat > "$W/pmp_$M.sby" <<X
[options]
mode $M
depth $D
[engines]
smtbmc ${SOLVER:-boolector}
[script]
read_slang --single-unit --allow-use-before-declare --top fpmp -D RISCV_FORMAL -D RISCV_FORMAL_ALTOPS -D SYNTHESIS -D FV_SECURE -I $C -I $R $C/five_sipp_esr_pkg.sv $(ls $C/*.sv | grep -v -e _pkg -e _ecc | tr '\n' ' ') $R/five_sipp_esr_trigger.sv $R/five_sipp_esr_core.sv $H/fcore.sv $H/pmp_props.sv
prep -flatten -top fpmp
X
echo "rtl $(cd "$R" && find . -name '*.sv' | sort | xargs sha256sum | sha256sum | cut -c1-16) mode $M depth $D"
cd "$W"; (ulimit -t "${T:-3600}"; sby -f "pmp_$M.sby" > "pmp_$M.log" 2>&1) || true
grep -E 'reached cover|unreached|failed assertion|DONE|successful proof' "pmp_$M.log" | sed 's/.*\(summary:\|engine_0:\|DONE\)/\1/' | sort -u
