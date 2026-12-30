# Verification

5-SIPP-ESR is built as a *golden reference*, so verification is central: from quick
self-checking smoke tests to lock-step co-simulation against an independent
golden model and a formal interface.

## Golden co-simulation

`build.sh cosim` runs the smoke program on the RTL **and** on an independent
golden **RV32IM ISA model** (`tools/golden_rv32im.py`), comparing the committed
instruction stream retire-by-retire (PC, instruction, register writes). Any
divergence is reported at the first mismatching instruction.

```
[cosim] MATCH — 142 retires identical. RTL is ISA-correct.
```

## Debug, trigger, AXI, and SECURE self-checks

- `build.sh debug` — halt / GPR access / resume / single-step over the Debug
  Module.
- `build.sh trigger` — execute breakpoint + load/store watchpoint, with
  near-miss negative controls.
- `build.sh undef` — reserved codes next to `ECALL`, `EBREAK`, `MRET`, `WFI`, the CSR
  instructions and the fences raise an illegal-instruction exception, in M- and U-mode.
- `build.sh axi` — AXI4-Lite bridge word/sub-word integrity (`OKAY` responses).
- `build.sh priv` — SECURE M/U privilege, user-trap delegation, PMP (including
  atomics) and Smepmp machine-mode-lockdown (`mseccfg.MML`) directed tests.

Every `build.sh` target exits non-zero unless the testbench
reports its PASS verdict; `run_tests.sh` runs them all and compares exit codes
and PASS/FAIL line counts with `tests/expected.txt`.

## RTOS integration test

`build.sh rtos` boots a real **FreeRTOS** image on the SoC and asserts a
multi-task transcript (queue + semaphore + preemptive timer tick), with a
negative control that disables the tick and confirms preemption is required.
