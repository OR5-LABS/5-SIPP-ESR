# Test Report: 5-SIPP-ESR

Tested RTL: commit `0a564ba`. Later commits change comments, scripts and documents. "Default" is `SECURE` = 0, "SECURE" is `SECURE` = 1.

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | Core, debug, triggers, interrupts, privilege, bridge, ECC, FreeRTOS | 13 groups, 46 PASS lines | 13 of 13 | [2](#2-repository-regression) |
| Directed programs | Privilege, PMP, interrupts, trigger priority, reserved codes | 18 + 9 + 58 + 4 runs | all pass | [3](#3-directed-tests) |
| RISC-V architecture tests | Behaviour of each extension and of the privileged ISA | 188 and 268 programs | default 188 of 188, SECURE 268 of 268 | [4](#4-risc-v-architecture-tests) |
| Random programs against Spike | Trap state, registers and stores at every instruction | 2,200,000 and 2,359,228 instructions | equal within the specification | [5](#5-random-programs) |
| Random programs against a model | Every retired instruction, with interrupts and debug halts | 2,000,000 instructions per configuration | 0 mismatches | [5](#5-random-programs) |
| `riscv-tests` | Upstream instruction and privilege tests | 113 programs | default 111, SECURE 112 | [6](#6-upstream-riscv-tests) |
| `riscv-formal` | Bounded checks from reset | 110 checks per configuration | 220 of 220 | [7](#7-formal-checks) |
| PMP proof | Access faults and their effects, SECURE | any number of cycles | proven | [7](#7-formal-checks) |
| Special tests | FreeRTOS, divider, compressed hints, CSR map | 4 tests | pass | [8](#8-special-tests) |
| All instruction codes | Decoder: legal or illegal | 2^30 32-bit codes, all 16-bit codes, both configurations | 0 wrong | [9](#9-all-instruction-codes) |
| Planted bugs | Test bench quality | 19 against Spike, 20 against the PMP proof | all found | [10](#10-test-bench-quality) |
| Board | CoreMark, Dhrystone at 105 MHz, default | 3 programs | validated | [11](#11-board) |

| Tool | Version |
| :--- | :--- |
| Verilator | 5.036, regression also with 5.020 |
| Icarus Verilog | 12.0 |
| GCC | 14.2.0; architecture tests: xPack 15.2.0-1; regression also with 13.2.0 |
| `riscv-arch-test` | `ff048d2`, expected values from Sail 0.17.1 |
| Spike | `7d673bd` |
| `riscv-tests` | `d11abcf` |
| `riscv-formal` | `c992aa6`, OSS CAD Suite 2026-12-26, solver boolector |
| Vivado | 2023.2 |

## 2. Repository regression

`./run_tests.sh` runs 13 groups and compares exit code and verdict lines with [tests/expected.txt](tests/expected.txt).

| Group (`build.sh ...`) | What it checks | Configuration | PASS lines | Result |
| :--- | :--- | :--- | :---: | :--- |
| `sim` | Smoke program: ALU, multiply, divide, branches, loads and stores, CSR, `ECALL`/`MRET` | default | 1 | pass |
| `cosim` | The 142 retired instructions of the smoke program against a Python RV32IM model | default | 1 | pass |
| `rvfi` | Order, next PC and `x0` writes of the RVFI trace | default | 2 | pass |
| `debug` | Over JTAG: IDCODE, halt, registers, `misa`, `dpc`, memory, resume, single step | default | 1 | pass |
| `trigger` | Execute breakpoint and store watchpoint, each with a near miss; a stopped instruction has no effect | default | 1 | pass |
| `trigprio` | Order of triggers, exceptions and interrupts of the same instruction | SECURE | 1 | pass |
| `irq` | Interrupt programs, debug halt and single step against interrupts | both | 9 | pass |
| `undef` | Reserved SYSTEM and MISC-MEM codes | both | 4 | pass |
| `priv` | User mode, PMP, Smepmp, vectored traps, `WFI` | SECURE | 19 | pass |
| `axi` | AXI4-Lite master bridge (standalone module) against a slave memory with wait states | module | 1 | pass |
| `ecc` | SECDED register file (standalone module): single-bit correction, double-bit detection | module | 1 | pass |
| `fpga` | Arty A7 bring-up SoC: UART output and LEDs | default | 1 | pass |
| `rtos` | FreeRTOS demo and its control | default | 4 | pass |

## 3. Directed tests

### Privilege and PMP: `build.sh priv`, 18 programs

Run with `SECURE` = 1 and `USER_TRAPS` = 1.

| Program | What it covers |
| :--- | :--- |
| `ustore_fault`, `ustore_ok` | U-mode store into a read-only and into a writable region |
| `ecall_u`, `ecall_m` | `ECALL` causes 8 and 11 |
| `ifetch_fault`, `ifetch_ok` | U-mode fetch without and with execute permission |
| `ucsr_u`, `ucsr_m` | Machine CSR read in U-mode and in M-mode |
| `udeleg`, `nodel` | Delegated and undelegated U-mode exception, `URET` |
| `mml` | Smepmp Machine Mode Lockdown: M-only and U-only rules, ignored rule writes, `RLB` |
| `upriv` | U-mode access to supervisor, hypervisor and machine CSRs, `MRET` in U-mode |
| `pmp_amo` | LR and AMO checked as load and store |
| `pmp_tor_lock` | A locked TOR entry locks its lower bound |
| `pmp_cross` | Accesses that cross the end of a region |
| `pmp_count` | CSRs of entries 8 to 15 read 0 |
| `mtvec_vec` | Vectored mode: exceptions at the base, interrupts at base + 4 × cause |
| `wfi_tw` | `WFI` in U-mode with `mstatus.TW` = 0 and 1 |

### Interrupts: `build.sh irq`, 9 results

| Program | What it covers | Configuration |
| :--- | :--- | :--- |
| `soc_irq_window` | An interrupt enabled by a CSR write or `MRET` is taken before the next instruction | both |
| `soc_irq_vectored` | A pending interrupt while `mtvec` is written | both |
| `soc_fencei_irq` | An interrupt during `FENCE.I` | default |
| `soc_idle_irq` | An interrupt in a loop of a single jump or branch | default |
| `priv_irq_mret` | A pending interrupt at `MRET` to U-mode | SECURE |
| `priv_illegal_mtval` | `mtval` of an illegal code in load or store format | SECURE |
| halt test bench | Halt requests and single steps with a pending interrupt: none is lost, none is taken while stepping | default |

### Trigger priority: `build.sh trigprio`, 58 runs

29 cases, each with the action "exception" and "enter Debug Mode". Execute triggers meet `ECALL`, `EBREAK`, an illegal code, a denied fetch, load and store, a misaligned AMO, a CSR write, `MRET` and a pending interrupt. Load/store triggers meet denied and misaligned accesses, LR, SC and AMO. The `m` and `u` bits are tested in both modes. All 58 pass.

### Reserved codes: `build.sh undef`, 4 runs

62 codes next to `ECALL`, `EBREAK`, `MRET`, `WFI`, the CSR instructions and the fences raise an illegal-instruction exception with the code in `mtval`; the defined codes work. Runs: default, SECURE in M-mode, in U-mode, and in U-mode with `mstatus.TW` = 1.

## 4. RISC-V architecture tests

`riscv-arch-test` `ff048d2`, self-checking programs with expected values from the Sail model 0.17.1.

| Group | Default | SECURE | Group | Default | SECURE |
| :--- | :---: | :---: | :--- | :---: | :---: |
| I | 39 / 39 | 39 / 39 | Zca | 26 / 26 | 26 / 26 |
| M | 8 / 8 | 8 / 8 | Zcb | 11 / 11 | 11 / 11 |
| Zmmul | 4 / 4 | 4 / 4 | Zicond | 2 / 2 | 2 / 2 |
| Zaamo | 9 / 9 | 9 / 9 | Zicsr | 6 / 6 | 6 / 6 |
| Zalrsc | 2 / 2 | 2 / 2 | Zifencei | 1 / 1 | 1 / 1 |
| Zba | 3 / 3 | 3 / 3 | Privileged: Sm | 27 / 27 | 27 / 27 |
| Zbb | 18 / 18 | 18 / 18 | Privileged: Exceptions | 7 / 7 | 8 / 8 |
| Zbc | 3 / 3 | 3 / 3 | Privileged: Interrupts | 12 / 12 | 22 / 22 |
| Zbkc | 2 / 2 | 2 / 2 | Privileged: PMP | - | 61 / 61 |
| Zbs | 8 / 8 | 8 / 8 | Privileged: U | - | 8 / 8 |

**Total: default 188 of 188, SECURE 268 of 268.**

## 5. Random programs

### Against Spike

[verif/spike](verif/spike/run.sh) links Spike `7d673bd` as a library. Before every instruction, trapping ones included, it compares PC, encoding, privilege, `mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mtval`, `mscratch` and, with SECURE, the PMP registers and `mseccfg`; after it the register write and the stores; at the end of each program the whole memory. An interrupt that a CSR write or `MRET` enables must be taken before the next instruction.

| | Default | SECURE |
| :--- | ---: | ---: |
| Seeds | 200001 - 200220 | 200001 - 200270 |
| Instructions | 2,200,000 | 2,359,228 |
| In User mode | - | 104,010 |
| Traps | 53,462 | 104,073 |
| Interrupts (external, software, timer) | 99,250 | 110,301 |
| Interrupts directly after the enabling write or return | 87,467 | 99,086 |
| Clock cycles | 4,016,318 | 4,737,316 |

Every difference is one that the specification leaves to the implementation:

| Difference | Default | SECURE |
| :--- | ---: | ---: |
| Misaligned LR, SC, AMO: misaligned exception instead of access fault | 6,563 | 3,433 |
| `mtval` = 0 for an illegal instruction | 1,653 | 870 |
| SC fails after another store, atomic, trap or return since LR (spurious failure allowed) | 1,077 | 296 |
| `mcycle` counts clock cycles | 629 | 261 |
| `marchid` | 272 | 88 |
| `mip` shows the interrupt lines | 120 | 48 |
| Misaligned access over two PMP rules, each word allowed: the core splits the access | - | 4,078 |
| Misaligned access, second word denied: `mtval` is the address of that word | - | 1,598 |

### Against an instruction-set model

Machine-mode programs of 10,000 instructions with traps, timer interrupts and reserved codes; half of the seeds with debug halts.

| Configuration | Programs | Instructions | Cycles | Traps | Interrupts | Halts | Mismatches |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| Default | 200 | 2,000,000 | 3,427,226 | 58,464 | 24,272 | 25,743 | 0 |
| SECURE | 200 | 2,000,000 | 3,877,162 | 57,796 | 26,863 | 29,009 | 0 |

## 6. Upstream riscv-tests

`riscv-tests` `d11abcf`: default 111 of 113, SECURE 112 of 113.

| Group | Default | SECURE | Group | Default | SECURE |
| :--- | :---: | :---: | :--- | :---: | :---: |
| `rv32ui` | 43 / 43 | 43 / 43 | `rv32uzbc` | 3 / 3 | 3 / 3 |
| `rv32um` | 8 / 8 | 8 / 8 | `rv32uzbs` | 8 / 8 | 8 / 8 |
| `rv32ua` | 10 / 10 | 10 / 10 | `rv32uzicond` | 2 / 2 | 2 / 2 |
| `rv32uc` | 1 / 1 | 1 / 1 | `rv32uzcb` | 1 / 1 | 1 / 1 |
| `rv32uzba` | 3 / 3 | 3 / 3 | `rv32mi` | 14 / 16 | 15 / 16 |
| `rv32uzbb` | 18 / 18 | 18 / 18 | | | |

| Program | Configuration | Reason |
| :--- | :--- | :--- |
| `rv32mi/zicntr` | both | Reads the user-level counters; here a read raises an illegal-instruction exception, and the counters are `mcycle` and `minstret` |
| `rv32mi/pmpaddr` | default | Tests the PMP, which belongs to SECURE |

## 7. Formal checks

### riscv-formal

`riscv-formal` `c992aa6` on the RVFI port, solver boolector. A check passes when no program and no memory content leads to a violation within the given number of cycles from reset.

| Checks | Number | Default: cycles | Default | SECURE: cycles | SECURE |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Consistency: `causal`, `cover`, `ill`, `pc_bwd`, `pc_fwd`, `reg`, `unique` | 7 | 10 | 7 / 7 | 14 | 7 / 7 |
| RV32IMC instructions | 70 | 10 | 70 / 70 | 12 | 70 / 70 |
| Zba, Zbb, Zbc, Zbs instructions | 32 | 10 | 32 / 32 | 12 | 32 / 32 |
| `liveness` | 1 | 24 | 1 / 1 | 28 | 1 / 1 |
| **Total** | **110** | | **110 / 110** | | **110 / 110** |

Settings: multiply and divide use the alternative operations of `riscv-formal`; software writes neither `tdata1` nor `mseccfg`; the debug port is idle; with SECURE, an access fault of the checked instruction itself is left to the PMP proof.

### PMP proof (SECURE)

k-induction with a second model of the PMP rules, written from the privileged specification: `verif/formal/pmp_run.sh <rtl> <work dir> prove 3`. It holds for any number of cycles, any program and any PMP rules, with `mseccfg` = 0 and the debug port idle.

| Property | Result |
| :--- | :--- |
| An access fault is reported only if the rules deny the access, with the right cause | proven |
| A denied access always traps or enters Debug Mode | proven |
| A denied fetch, load, store or atomic makes no data-bus access | proven |
| An instruction with an access fault writes no register | proven |
| A denied fetch changes no CSR and does not execute `MRET` | proven |

All cases of the properties are reachable (`cover`, 14 cycles).

## 8. Special tests

| Test | Method | Result |
| :--- | :--- | :--- |
| FreeRTOS | Queue with 8 values in order, 8 semaphore takes, a compute-bound task that the timer tick interrupts | pass |
| FreeRTOS without the timer tick | The same program must stall | stalls |
| Divider unit | 8,000,400 divides and remainders, random and corner cases, against C arithmetic; 2 to 19 cycles (unit unchanged since `94d27e5`) | 0 wrong |
| Compressed hints | `verif/tb/hint_test.S`, both configurations | pass |
| CSR map | All 4,096 CSR addresses read in M-mode on the core and on Spike | same set, except for optional CSRs of Spike: `mcountinhibit`, `tdata3`, `mcontext`, PMP entries 16 to 63 |

## 9. All instruction codes

Every code went through the decoder of the core and was compared with the instructions of the declared extensions (table from `riscv-opcodes`).

| Codes | Configuration and mode | Executed without a definition | Defined, but trapped |
| :--- | :--- | :---: | :---: |
| All 2^30 32-bit codes | default, M | 0 | 0 |
| All 2^30 32-bit codes | SECURE, M | 0 | 0 |
| SYSTEM opcode | SECURE, U, `mstatus.TW` = 0 and 1 | 0 | 0 |
| All 16-bit codes | both | 0 | 0 |

## 10. Test bench quality

### Bugs planted for the comparison with Spike

One change at a time in a copy of the RTL ([plant.py](verif/spike/plant.py)). 19 of 19 found; the entry is the first difference.

| Planted bug | Configuration | Found at |
| :--- | :--- | :--- |
| `mepc` of an interrupt is the next instruction | SECURE | seed 1, instruction 358 |
| `MPRV` ignored | SECURE | seed 1, instruction 834 |
| TOR upper bound included | SECURE | seed 49, instruction 4,177 |
| Timer before software interrupt | default | seed 2, instruction 395 |
| Wrong vector offset | default | seed 1, instruction 540 |
| Trapping instructions counted in `minstret` | default | seed 2, instruction 1,890 |
| `mstatus.TW` ignored | SECURE | seed 4, instruction 3,383 |
| Second word of an access not checked by the PMP | SECURE | seed 1, instruction 1,778 |
| `MRET` always sets `MIE` | SECURE | seed 1, instruction 101 |
| Interrupt one instruction late | default | seed 2, instruction 289 |
| Vector target one instruction late | default | seed 22, instruction 3,825 |
| `mtval` of an illegal load or store code is the data address | SECURE | seed 3, instruction 569 |
| Instruction not dropped when an interrupt is taken | default | seed 1, instruction 297 |
| `MRET` executed although its fetch is denied | SECURE | seed 12, instruction 221 |
| SC always succeeds | default | seed 1, instruction 940 |
| `ECALL`, `EBREAK`, `MRET`, `WFI` with non-zero register fields run | default | seed 1, instruction 270 |
| The same | SECURE | seed 1, instruction 451 |
| SYSTEM codes with funct3 = 4 run | default | seed 7, instruction 793 |
| MISC-MEM codes with funct3 2 to 7 run | default | seed 13, instruction 145 |

### Faults planted for the PMP proof

20 of 20 found, each by the property that covers it.

| Planted fault | Number |
| :--- | :---: |
| `MRET` or a CSR write executed although the fetch is denied | 2 |
| Trapping instruction writes its register | 1 |
| Trapping load, store or atomic stays in the pipeline | 3 |
| Trapping instruction uses the data bus | 1 |
| Fetch fault missing or with the wrong cause | 2 |
| Load fault or store fault missing | 2 |
| Denied load or store neither traps nor uses the bus | 1 |
| Fetch, load or store fault without a reason | 3 |
| Load and store causes exchanged | 2 |
| Wrong bus address or direction in a multi-beat access | 3 |

### Controls

- Each trap test in `build.sh priv` for stores, fetches, `ECALL`, CSRs and delegation has a counterpart that must not trap or must take the other path.
- `trigger` contains a near miss for each trigger kind, which must not halt the core.
- A corrupted `rv32ui/add` is reported with `tohost` = 5 in both configurations.
- FreeRTOS without the timer tick must stall.

## 11. Board

Digilent Arty A7-100T, RTL `0a564ba` at 105 MHz, default configuration, code and data in block RAM, GCC 14.2.0. The board prints its own result over the UART.

| Program | Run | Clock ticks | Time | Score | Self-check |
| :--- | :--- | ---: | ---: | :--- | :--- |
| CoreMark 1.0, `rv32im` | 5,250 iterations | 1,434,918,583 | 13.7 s | **3.659 CoreMark/MHz**, 384.2 CoreMark | all CRCs right |
| CoreMark 1.0, `rv32imc` | 5,250 iterations | 1,493,417,922 | 14.2 s | **3.515 CoreMark/MHz**, 369.1 CoreMark | all CRCs right |
| Dhrystone 2.1 | 1,000,000 runs | 330,000,069 | 3.1 s | **1.725 DMIPS/MHz**, 181.1 DMIPS | all values right |

Flags: CoreMark (unmodified EEMBC sources) `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`; Dhrystone `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Scores are computed from the ticks and rounded.

The same SoC in simulation, 10 iterations of CoreMark: `rv32im` 2,732,916 ticks (3.659 CoreMark/MHz), `rv32imc` 2,844,600 ticks (3.515 CoreMark/MHz).

Earlier versions: commit `3aa57f9` at 95 MHz, 3.591 CoreMark/MHz and 1.704 DMIPS/MHz; the version before it at 40 MHz, 3.600 CoreMark/MHz.

### Instruction timing

Design values, taken from the RTL.

| Instruction / hazard | Cycles | Mechanism |
| :--- | :--- | :--- |
| ALU, shifts, LUI/AUIPC, not-taken branch | 1 | EX/MEM and MEM/WB forwarding, no bubble for dependent code |
| Load, store | 1 | Address in EX, data in MEM; one bubble if the next instruction uses a load |
| Load or store that crosses a word boundary | 2 | Two beats in MEM |
| LR, SC | 1 | One bubble if the next instruction uses the result |
| AMO read-modify-write | 3 | Read, modify, write in MEM |
| Access or instruction over two words, `SECURE=1` | +1 | Second PMP lookup |
| CSR access | 1 | In EX; the instruction after a write to `mstatus`, `mie` or `mtvec` waits one cycle |
| MUL, MULH* | 1 | Partial products registered in EX, summed in MEM; one bubble if the next instruction uses the result |
| CLZ, CTZ, CPOP, MIN*, MAX*, CLMUL* | 1 | Result in MEM; one bubble if the next instruction uses it |
| DIV, REM | 3 - 20 | Two quotient bits per cycle, dividend aligned to the divisor first; 2 - 19 cycles from start to result in the unit test (§3) |
| Predicted branch, jump, return | 1 | Target buffer, direction counters, return stack |
| JAL, return or predicted-taken branch found in ID | 2 | Redirect from ID |
| Misprediction, trap, MRET, FENCE.I | 4 | Registered redirect from EX |

## 12. FPGA implementation

Benchmark SoC on `xc7a100tcsg324-1`, Vivado 2023.2, default configuration, 105 MHz: setup slack +0.265 ns, hold slack +0.073 ns, all timing constraints met.

| Part | LUTs | Registers | Block RAM | DSP |
| :--- | ---: | ---: | :---: | :---: |
| Whole design | 5,239 | 2,068 | 24 | 4 |
| **Core** | **5,174** (8.2 % of the device) | **1,933** | **0** | **4** |
| - pipeline, predictor, ALU, multiplier | 3,018 | 1,004 | 0 | 4 |
| - divider | 845 | 236 | 0 | 0 |
| - CSR file | 753 | 572 | 0 | 0 |
| - triggers | 449 | 121 | 0 | 0 |
| - register file | 110 | 0 | 0 | 0 |

254 of the LUTs of the core are used as memory. A LUT shared by two parts counts in both.

## 13. Tool versions of the regression

| Round | Verilator | GCC | Icarus Verilog | Result |
| :--- | :--- | :--- | :--- | :--- |
| Main | 5.036 | 14.2.0 | - | 10 of 10 groups (`axi`, `ecc` and `rtos` use Icarus Verilog, next row) |
| Versions of the GitHub workflow | 5.020 | 13.2.0 | 12.0 | 13 of 13 groups |

## 14. Errors found and fixed

| Error | Found by | Fixed in |
| :--- | :--- | :--- |
| Interrupts below M-mode depended on `MIE`; wrong interrupt priority; misaligned atomics and unknown CSRs did not trap; reserved fields of `mstatus`, `mie`, `pmpcfg` were kept; `mcycle` was read-only; `mtval` of a fault over two words | architecture tests | `e863f3a` |
| `mstatus.TW` missing | architecture tests, 266 of 268 before | `c65ed51` |
| An interrupt enabled by a CSR write or `MRET` was taken one instruction late | comparison with Spike | `c4ea35f` |
| `mtval` of an illegal code in load or store format was the data address (SECURE) | comparison with Spike | `c4ea35f` |
| Triggers ranked below exceptions of the same instruction; a stopped CSR write or `MRET` took effect; atomics and the `u` bit did not match | review; `trigprio` fails in 46 of 58 runs before the fix | `6f27d28` |
| `MRET` in a word whose fetch is denied changed `mstatus` | review; now a property of the PMP proof | `6f27d28` |
| Reserved codes of `ECALL`, `EBREAK`, `MRET`, `WFI`, SYSTEM funct3 = 4 and MISC-MEM funct3 2 to 7 were executed | check of all instruction codes, `undef` | `0a564ba` |

## 15. Reproducing the results

```bash
./run_tests.sh                                                                  # sections 2 and 3
verif/spike/run.sh <spike source> <spike build> <work dir> 200001 220 10000     # section 5, Spike (SECURE: 270 seeds)
verif/spike/run.sh <spike source> <spike build> <work dir> 1 100 10000 plant    # section 10, Spike
RISCV_FORMAL=<checkout> D=10 verif/formal/run.sh rtl <work dir> rv32imc 0       # section 7
verif/formal/pmp_run.sh rtl <work dir> prove 3                                  # section 7, PMP proof

fpga/arty_bench/sw/build.sh coremark -f 105 -o cm.mem                           # section 11
vivado -mode batch -source fpga/arty_bench/scripts/build.tcl -tclargs cm.mem 105 out
fpga/arty_bench/board.sh out/core.bit coremark.txt coremark
```

The architecture tests and the other formal runs are described in [verif/README.md](verif/README.md).
