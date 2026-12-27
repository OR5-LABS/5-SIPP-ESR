#!/usr/bin/env bash
# equiv.sh <repo> <commit A> <commit B> <work dir> [parameters for A, e.g. "-G SECURE=1"] [parameters for B, default: as A]
# Formal equivalence of a core in two commits, plain RTL, no formal defines. Registers are matched by
# name; memories are compared bit by bit (no equiv_struct: it can pair the wrong inputs of regrouped gates). "proven" holds for any number of cycles.
set -euo pipefail
G=$1 A=$2 B=$3 W=$4 P=${5:-}; Q=${6-$P}; mkdir -p "$W"; W=$(realpath "$W")
one(){ local d=$W/$2; mkdir -p "$d"; git -C "$G" archive "$1" $(git -C "$G" ls-tree --name-only "$1" | grep -xE 'rtl|shared') | tar x -C "$d"
  local top files inc; case $(basename "$(realpath "$G")") in
    3-SIPP-E[MNS]) local n; n=$(basename "$(realpath "$G")" | cut -d- -f3 | tr A-Z a-z); top=three_sipp_${n}_core; inc="$d/rtl $d/shared/three_sipp_esr/rtl"
      files="$(ls $d/shared/three_sipp_esr/rtl/three_sipp_esr_{pkg,regfile,immgen,rvc,csr,branch}.sv 2>/dev/null) $d/rtl/three_sipp_fetch.sv $d/rtl/three_sipp_div.sv $d/rtl/three_sipp_alu.sv $d/rtl/$top.sv";;
    3-SIPP-ESR) top=three_sipp_es_core; inc="$d/rtl $d/rtl/common"; files="$(ls $d/rtl/common/*.sv | grep -v _ecc) $d/rtl/three_sipp_esr_core.sv";;
    *) echo "unknown core"; exit 1;; esac
  yosys -q -p "read_slang --single-unit --allow-use-before-declare --top $top $3 -D SYNTHESIS $(printf -- '-I %s ' $inc) $(echo $files); hierarchy -top $top; proc; flatten; opt -full; memory -nomap; opt -full; memory_map; opt_clean -purge; rename -top top; write_rtlil $W/$2.il"; }
one "$A" a "$P"; one "$B" b "$Q"
yosys -q -p "read_rtlil $W/a.il; rename top gold; read_rtlil $W/b.il; rename top gate; equiv_make gold gate eq; hierarchy -top eq; opt_clean; equiv_simple; equiv_induct; tee -o $W/status equiv_status" > "$W/log" 2>&1 || true
echo "$(basename "$(realpath "$G")") $A ${P:-default} vs $B ${Q:-default}: $(grep -E 'Of those|Equivalence' "$W/status" 2>/dev/null | tr -s ' ' | tr '\n' ' ')$(grep -m1 ERROR "$W/log")"
