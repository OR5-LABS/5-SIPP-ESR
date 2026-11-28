# riscv-arch-test (v2.7.4) on 5-SIPP-ESR

Official RISC-V Architecture Test suite, legacy framework with the upstream
reference signatures in the suite repository. Suites run: rv32i_m
`I`, `M`, `C`, `privilege`, `Zifencei` (90 tests).

    ./build.sh arch          # build the simulator and run all suites
    make arch                # same
    python3 arch-test/run_arch_test.py [--suite I|M|C|privilege|Zifencei] [--test NAME] [-j N]

The suite is fetched on demand (`git clone --branch 2.7.4`) into the ignored
`arch-test/riscv-arch-test`; `riscv-test-suite` and `riscv-test-env` are
symlinks into it. An existing checkout can be linked in by hand:
`ln -s <path-to-riscv-arch-test-2.7.4> arch-test/riscv-arch-test`.

## Harness

- `tb/tb_five_sipp_esr_arch.sv` instantiates `five_sipp_esr_soc` with 2 MB
  IMEM/DRAM (the default 64 KB is too small for the larger branch/jal tests,
  0.2-1.7 MB). Images are linked at 0x0 (reset PC); code, data and signature
  live in IMEM. The SoC drops data stores to IMEM, so the testbench mirrors
  them into IMEM (unified code+data RAM, as in `fpga/five_sipp_esr_fpga.sv`
  and the `+IMEM_RW` mode of `tb_five_sipp_esr.sv`).
- A store to 0x2000_0000 (tohost) ends the run; the words between
  `begin_signature` and `end_signature` are written out and compared with the
  upstream `*.reference_output` file, line by line.
- `target/five_sipp_esr/` holds `model_test.h`, `link.ld`, `entry.S`.
- Misaligned loads/stores are done in hardware (two-beat access in the MEM
  stage, `mem_mis` / `beat2` in `rtl/five_sipp_esr_core.sv`), not trapped. The
  upstream privilege references assume traps, so for the five
  `misalign-{lw,lh,lhu,sh,sw}-01` tests the runner accepts the hardware-
  misaligned golden signature in `HW_MISALIGNED_GOLDEN` instead
  (`--no-hw-misaligned` disables it). The other tests use the upstream
  references unchanged.

## Excluded / not covered

No test of the selected suites is skipped. Not covered because riscv-arch-test
2.7.4 has no such suite: A (atomics), B / Zba / Zbb / Zbs / Zbc, Zcb. PMP and
U-mode (SECURE configuration) are not exercised by the 2.7.4 suites; the
default SECURE=0 SoC is tested.

## Result

86 of 90 pass. Failing:

- `privilege/ebreak`, `C/cebreak-01`: word 5 (mtval) is 0 for EBREAK; the
  reference expects mtval = address of the EBREAK. The privileged spec allows
  either value, the reference signature does not.
- `C/clui-01`: `c.lui x0, 1` (a HINT, must execute as a NOP) is decoded as
  illegal in `rtl/common/five_sipp_esr_rvc.sv` (`rd_full == 0` branch of
  C.LUI); the trap goes to mtvec = 0 and the test restarts forever (timeout).
- `Zifencei/Fencei`: FENCE.I is a NOP and the already-fetched next
  instruction is not flushed, so a store that rewrites it is not seen
  (x2/x3 stay 0 instead of 0x12/0x42).
