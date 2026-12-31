# Verification

This page describes the regression in this repository. The results of the architecture
tests, `riscv-tests`, the comparison with Spike, the formal checks and the PMP proof are in the
[test report](https://github.com/OR5-LABS/5-SIPP-ESR/blob/main/tests.md).

## Co-simulation

`build.sh cosim` runs the smoke program on the RTL **and** on an independent
Python **RV32IM model** (`tools/golden_rv32im.py`), comparing every retired
instruction (PC, instruction, register writes) and reporting the first mismatch.

```
[cosim] MATCH — 142 retires identical.
```

## Debug, trigger, AXI, and SECURE self-checks

- `build.sh debug` — halt / register and memory access / resume / single-step over the
  Debug Module.
- `build.sh trigger` — execute breakpoint + store watchpoint, with
  near-miss negative controls.
- `build.sh trigprio` — 58 runs of triggers against exceptions, interrupts, CSR writes and
  `MRET` of the same instruction.
- `build.sh irq` — interrupts enabled by a CSR write or `MRET`, vectored traps, debug halt
  and single step.
- `build.sh undef` — reserved codes next to `ECALL`, `EBREAK`, `MRET`, `WFI`, the CSR
  instructions and the fences raise an illegal-instruction exception, in M- and U-mode.
- `build.sh axi` — AXI4-Lite bridge word/sub-word integrity (`OKAY` responses).
- `build.sh ecc` — unit test of the standalone SECDED register file.
- `build.sh fpga` — the FPGA bring-up SoC: UART output and LEDs.
- `build.sh priv` — SECURE M/U privilege, user-trap delegation, PMP (including
  atomics) and Smepmp machine-mode-lockdown (`mseccfg.MML`) directed tests.

Every `build.sh` target exits non-zero unless the testbench
reports its PASS verdict; `run_tests.sh` runs them all and compares exit codes
and PASS/FAIL line counts with `tests/expected.txt`.

## RTOS integration test

`build.sh rtos` runs a **FreeRTOS** image on the SoC and checks the output of
several tasks (queue + semaphore + preemptive timer tick), with a negative control: with
the tick disabled the demo must stall.
