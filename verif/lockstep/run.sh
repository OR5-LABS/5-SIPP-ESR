#!/usr/bin/env bash
# run.sh <work dir> <vtop> [SECURE 0|1] [first seed] [seeds per test]
# Random programs from riscv-dv's Python generator (pyflow, no commercial simulator), run on
# Spike and on the RTL and compared instruction by instruction.
# The test type "own" uses gen.py instead (see there why); TESTS selects the types.
# Needs RISCV_DV (checkout), DV_PY (python with pyvsc), SPIKE, GCC_PREFIX.
set -uo pipefail
W=$1 X=$(realpath "$2") SEC=${3:-0} S0=${4:-1} N=${5:-2}; H=$(cd "$(dirname "$0")" && pwd); : "${RISCV_DV:?}" "${DV_PY:?}" "${SPIKE:?}" "${GCC_PREFIX:?}"
mkdir -p "$W"; cd "$RISCV_DV"; T=pygen/pygen_src/target/sipp_esr5; mkdir -p $T
sed 's/riscv_instr_group_t.RV32B\]/riscv_instr_group_t.RV32A]/; s/^support_umode_trap = 0/support_umode_trap = 0/' pygen/pygen_src/target/rv32imcb/riscv_core_setting.py > $T/riscv_core_setting.py
cp pygen/pygen_src/target/rv32imcb/__init__.py $T/ 2>/dev/null
ISA=rv32imac_zicsr_zifencei_zba_zbb_zbs_zbc_zcb_zicond; PRIV=m; [ $SEC = 1 ] && PRIV=mu
C="+instr_cnt=${CNT:-4000} +num_of_sub_program=3 +directed_instr_0=riscv_load_store_rand_instr_stream,10 +directed_instr_1=riscv_loop_instr,4 +directed_instr_3=riscv_load_store_hazard_instr_stream,10 +directed_instr_4=riscv_jal_instr,4"
declare -A OPT=(
  [arith]="+instr_cnt=${CNT:-4000} +num_of_sub_program=0 +no_fence=1 +no_data_page=1 +no_branch_jump=1"
  [rand]="$C" [unaligned]="$C +enable_unaligned_load_store=1"
  [amo]="$C +directed_instr_5=riscv_lr_sc_instr_stream,10 +directed_instr_6=riscv_amo_instr_stream,10"
  [jump]="+instr_cnt=${CNT:-4000} +num_of_sub_program=5 +directed_instr_1=riscv_jal_instr,20"
  [illegal]="$C +illegal_instr_ratio=5" )
for t in ${TESTS:-arith rand unaligned amo jump illegal}; do for ((s=S0; s<S0+N; s++)); do n=${t}_$s
  if [ $t = own ]; then python3 "$H/gen.py" $s ${CNT:-4000} $SEC > "$W/${n}_0.S"; else
  (ulimit -t ${GT:-1800}; PYTHONPATH=$PWD/pygen $DV_PY pygen/pygen_src/test/riscv_instr_base_test.py --num_of_tests=1 --start_idx=0 --asm_file_name="$W/$n" --target=sipp_esr5 --log_file_name="$W/$n.gen" --seed=$s ${OPT[$t]//+/--} > "$W/$n.gen.out" 2>&1); fi
  a=$W/${n}_0.S; [ -s "$a" ] || { echo "$n GEN_FAILED: $(tail -1 "$W/$n.gen.out" | cut -c1-150)"; continue; }
  ${GCC_PREFIX}gcc -static -mcmodel=medany -nostdlib -nostartfiles -I"$RISCV_DV/user_extension" -T"$RISCV_DV/scripts/link.ld" -march=$ISA -mabi=ilp32 "$a" -o "$W/$n.elf" 2> "$W/$n.cc" || { echo "$n ASM_FAILED: $(grep -m1 rror "$W/$n.cc" | cut -c1-150)"; continue; }
  th=$(${GCC_PREFIX}nm "$W/$n.elf" | awk '$3=="tohost"{print $1}')
  (ulimit -t 120; $SPIKE --isa=$ISA --priv=$PRIV --misaligned -m0x80000000:0x1000000 -l --log-commits --log="$W/$n.spike" "$W/$n.elf" > /dev/null 2>&1)
  "$X" "$W/$n.elf" +tohost=$th +trace="$W/$n.rtl" +max=5000000 > "$W/$n.sim" 2>&1
  echo "$n $(python3 "$H/compare.py" "$W/$n.rtl" "$W/$n.spike" | tee "$W/$n.cmp" | head -1)"
done; done
