#!/usr/bin/env bash
# formal/run_formal.sh — Run SymbiYosys BMC / Verilator formal elaboration check
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v sby &>/dev/null; then
  echo "Running SymbiYosys bounded model check..."
  sby -f formal/five_sipp_esr.sby
else
  echo "sby not on PATH; running Verilator --lint-only formal SVA elaboration check..."
  C=rtl/common
  verilator --lint-only -Wall -DFORMAL -DRISCV_FORMAL \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY -Wno-CASEINCOMPLETE -Wno-BLKSEQ -Wno-DECLFILENAME -Wno-MULTIDRIVEN \
    -I$C -Irtl \
    $C/five_sipp_esr_pkg.sv \
    $C/five_sipp_esr_alu.sv \
    $C/five_sipp_esr_regfile.sv \
    $C/five_sipp_esr_muldiv.sv \
    $C/five_sipp_esr_csr.sv \
    $C/five_sipp_esr_rvc.sv \
    $C/five_sipp_esr_immgen.sv \
    $C/five_sipp_esr_branch.sv \
    $C/five_sipp_esr_decode.sv \
    $C/five_sipp_esr_pmp.sv \
    rtl/five_sipp_esr_core.sv \
    formal/five_sipp_esr_formal.sv --top-module five_sipp_esr_formal
  echo "FORMAL ELABORATION: PASS (install sby + z3 to execute full BMC depth=25)"
fi
