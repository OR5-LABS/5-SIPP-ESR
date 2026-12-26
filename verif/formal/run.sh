#!/usr/bin/env bash
# run.sh <rtl dir> <work dir (ext4)> <isa> [SECURE] [-j N] : generate and run all checks.
# Needs yosys (built-in slang), sby, bitwuzla on PATH and RISCV_FORMAL=<riscv-formal checkout>.
set -uo pipefail
R=$1; W=$2; ISA=$3; SEC=${4:-0}; J=${J:-2}; H=$(cd "$(dirname "$0")" && pwd); : "${RISCV_FORMAL:?}"
mkdir -p $W; rm -rf $W/rtl; cp -r $R $W/rtl; (cd $W/rtl && find . -name '*.sv' | sort | xargs sha256sum | sha256sum | cut -c1-16) > $W/rtl.hash
bash $H/elab.sh $W/rtl $W/core.il $SEC || exit 1
C=$RISCV_FORMAL/cores/or5_$(basename $W); mkdir -p $C
sed "s|@ISA@|$ISA|;s|@IL@|$W/core.il|;s|@HERE@|$H|" $H/checks.cfg > $C/checks.cfg
(cd $C && python3 ../../checks/genchecks.py > gen.log) || { cat $C/gen.log; exit 1; }
cd $C/checks; ls *.sby | sed 's/.sby//' | grep -E "${FILTER:-.}" | xargs -P $J -I{} bash -c 'timeout ${T:-1800} sby -f {}.sby > {}.out 2>&1; s=$(cat {}/status 2>/dev/null | head -1); echo "{} ${s:-TIMEOUT}"' | tee $W/results.txt
echo "rtl $(cat $W/rtl.hash) isa $ISA SECURE=$SEC: $(grep -c PASS $W/results.txt) pass, $(grep -vc PASS $W/results.txt) not pass"
