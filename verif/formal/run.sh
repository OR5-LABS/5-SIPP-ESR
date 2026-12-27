#!/usr/bin/env bash
# run.sh <rtl dir> <work dir (ext4)> <isa> [SECURE] : generate and run the checks.
# Environment: D depth (10), TRIG trigger cycle (6), L liveness depth (D+14), SOLVER (boolector),
# FILTER regex, T CPU seconds per solver process (1500), J parallel checks (1).
# Bounded model checks from reset: PASS means "no counterexample within D cycles", not an
# unbounded proof. LIMIT means the CPU limit was hit: no result. Finished checks of the same RTL
# and settings are kept, so an interrupted run can simply be started again.
# Needs yosys (built-in slang), sby and the solver on PATH, RISCV_FORMAL=<riscv-formal checkout>.
set -uo pipefail
R=$1; W=$2; ISA=$3; SEC=${4:-0}; J=${J:-1}; D=${D:-10}; TRIG=${TRIG:-6}; L=${L:-$((D+14))}; SOLVER=${SOLVER:-boolector}; export T=${T:-1500}
H=$(cd "$(dirname "$0")" && pwd); : "${RISCV_FORMAL:?}"; mkdir -p $W
# one runner per work directory: a second one would replace the files under the first
exec 9> $W/lock; flock -n 9 || { echo "$W is in use by another run"; exit 1; }
hash=$(cd $R && find . -name '*.sv' | sort | xargs sha256sum | sha256sum | cut -c1-16)
key="$hash ${CORE:-esr5} $(cat $H/*.sv $([ ${CORE:-esr5} = esr5 ] || ls $H/cores/*) $H/checks.cfg | sha256sum | cut -c1-16) $ISA $SEC $D $TRIG $L $SOLVER"
C=$RISCV_FORMAL/cores/or5_$(basename $W); mkdir -p $C
if [ "$(cat $W/key 2>/dev/null)" != "$key" ]; then
  rm -rf $W/rtl $W/key $C/checks; cp -r $R $W/rtl
  SDEF=""; SCOV=""; [ $SEC = 1 ] && { SDEF="\`define FV_SECURE"; SCOV="always @* if (!reset) begin cover (rvfi_valid \&\& !rvfi_trap \&\& rvfi_mode == 2'b00); cover (rvfi_valid \&\& !rvfi_trap \&\& rvfi_mode == 2'b11); end"; }
  # cores that trap on misaligned accesses use the aligned memory convention
  case ${CORE:-esr5} in es3|es5) SDEF="${SDEF:+$SDEF\n}\`define RISCV_FORMAL_ALIGNED_MEM";; esac
  # 3-SIPP-ES has machine mode only; "SECURE=1" stands for its capability faults there
  [ "${CORE:-esr5}" = es3 ] && SCOV=""
  bash $H/elab.sh $W/rtl $W/core.il $SEC || exit 1
  sed "s|@ISA@|$ISA|;s|@IL@|$W/core.il|;s|@HERE@|$H|;s|@D@|$D|g;s|@T@|$TRIG|g;s|@L@|$L|g;s|@SOLVER@|$SOLVER|;s|@SECDEF@|$SDEF|;s|@SECCOVER@|$SCOV|" $H/checks.cfg > $C/checks.cfg
  (cd $C && python3 ../../checks/genchecks.py > gen.log) || { cat $C/gen.log; exit 1; }
  echo "$key" > $W/key
fi
cd $C/checks || exit 1
one() { local s; s=$(cut -d' ' -f1,3 $1/status 2>/dev/null | head -1)
  case "$s" in PASS*|FAIL*) ;; *) (ulimit -t $T; sby -f $1.sby > $1.out 2>&1); s=$(cut -d' ' -f1,3 $1/status 2>/dev/null | head -1);
    case "$s" in PASS*|FAIL*) ;; *) grep -qE 'returncode=(137|152|-9|-24)|Killed|CPU time' $1.out && s=LIMIT || s="${s:-ERROR}";; esac;; esac
  echo "$1 $s"; }
export -f one
ls *.sby | sed 's/.sby//' | grep -E "${FILTER:-.}" | xargs -P $J -I{} bash -c 'one {}' | tee $W/results.txt
echo "rtl $hash isa $ISA SECURE=$SEC depth=$D trig=$TRIG liveness=$L solver=$SOLVER cpu-limit=${T}s: $(grep -c PASS $W/results.txt) pass, $(grep -vc PASS $W/results.txt) not pass"
