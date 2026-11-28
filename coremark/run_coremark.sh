#!/usr/bin/env bash
# run_coremark.sh [iterations] -- build CoreMark and run it on the 5-SIPP-ESR
# RTL simulation (sim/tb_five_sipp_esr, built by ../build.sh sim).  The run
# passes when CoreMark reports "Correct operation validated" and the testbench
# ends with its "[TB] PASS" verdict (tohost = 1).
set -uo pipefail
cd "$(dirname "$0")"
ITER="${1:-100}"
echo "Building CoreMark for simulation ($ITER iterations)..."
./src/build_coremark.sh "$ITER" || { echo "CoreMark: FAIL (build error)"; exit 1; }
if [ ! -x ../sim/tb_five_sipp_esr ]; then
  echo "Building 5-SIPP-ESR simulator..."
  (cd .. && bash ./build.sh sim > /dev/null 2>&1)
fi
[ -x ../sim/tb_five_sipp_esr ] || { echo "CoreMark: FAIL (no simulator)"; exit 1; }
echo "Running CoreMark on 5-SIPP-ESR simulation..."
log=$(mktemp)
../sim/tb_five_sipp_esr +IMEM=src/coremark.hex +MAXCYC=${MAXCYC:-100000000} > "$log" 2>&1
cat "$log"
rc=0
if grep -q 'Correct operation validated' "$log"; then echo "CoreMark: PASS (correct operation validated)"
else echo "CoreMark: FAIL (no 'Correct operation validated')"; rc=1; fi
grep -q '^\[TB\] PASS' "$log" || { echo "CoreMark: FAIL (no [TB] PASS verdict)"; rc=1; }
rm -f "$log"
exit $rc
