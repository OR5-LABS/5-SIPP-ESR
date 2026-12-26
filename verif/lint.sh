#!/usr/bin/env bash
# lint.sh [rtl dir]   Verilator lint, all warnings on, both configurations. Waivers: verif/lint.vlt
set -uo pipefail
H=$(cd "$(dirname "$0")" && pwd); R=${1:-$H/../rtl}; rc=0
for s in 0 1; do
  verilator --lint-only -Wall --top five_sipp_esr_core -GSECURE=$s -I$R/common -I$R $H/lint.vlt $R/common/five_sipp_esr_pkg.sv \
    $(ls $R/common/*.sv | grep -v -e _pkg -e _ecc) $R/five_sipp_esr_trigger.sv $R/five_sipp_esr_core.sv > /tmp/lint.$$ 2>&1
  n=$(grep -c '^%\(Warning\|Error\)-\?' /tmp/lint.$$); echo "SECURE=$s: $n messages"
  grep -oE '^%(Warning|Error)-?[A-Z0-9]*' /tmp/lint.$$ | sort | uniq -c; [ "${V:-0}" = 1 ] && grep '^%' /tmp/lint.$$; [ $n = 0 ] || rc=1
done; rm -f /tmp/lint.$$; exit $rc
