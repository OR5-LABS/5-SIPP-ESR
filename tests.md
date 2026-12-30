# Verification & Test Report — 5-SIPP-ESR

**Core Identity:** 5-SIPP-ESR — 5-Stage In-Order RV32IMACB Embedded Core with M/U Privilege & FreeRTOS BSP  
**Target Architecture:** `RV32IMACB + Zicsr + Zbc + PMP`  
**Pipeline Microarchitecture:** 5-Stage Classic In-Order Pipeline (Fetch, Decode, Execute, Memory, Writeback)   
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification References:** `riscv-tests` (`d11abcf`), RISC-V certification tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1), random lockstep against an instruction-set model, `riscv-formal` (bounded) and an RVFI trace monitor  
**Verification Harness:** Automated regression via `./run_tests.sh` (tracked in `tests/expected.txt`)  
**Overall Verification Verdict:** **PASS** (all regression targets; recorded upstream ISA test and `riscv-arch-test` results from RTL simulation, with CoreMark and Dhrystone measured on the Arty A7-100T FPGA)  

---

## Test Summary

Every test run on the present core, RTL commit `0a564ba`, where no other commit is named. "Formal" means that the checked property holds for every program and memory content, up to the stated number of cycles, or without limit where it says proven.

| Test | Method | Result | Record |
| :--- | :--- | :--- | :--- |
| Regression: smoke, co-simulation, trace, debug, triggers, trigger priority, interrupts, undefined codes, privilege, AXI bridge, ECC unit, FPGA top, FreeRTOS (`run_tests.sh`) | simulation | 13 of 13 groups |  |
| RISC-V architecture tests, `riscv-arch-test` `ff048d2`, Sail 0.17.1 | simulation | 188 of 188; `SECURE=1` 268 of 268 | [act_secure1.txt](verif/results/act_secure1.txt) |
| Upstream `riscv-tests` `d11abcf` | simulation | 111 of 113; `SECURE=1` 112 of 113 | [final_0a564ba.txt](verif/results/final_0a564ba.txt) |
| Every instruction code: decoder against the declared extensions, SYSTEM also in User mode | simulation | all 32-bit and all 16-bit codes in both configurations, no undefined code executed, no defined one refused (harness not in this repository) | [final_0a564ba.txt](verif/results/final_0a564ba.txt) |
| Random Machine-mode programs with traps and timer interrupts, in lockstep with an instruction-set model | simulation | 2,000,000 instructions in each configuration, 0 mismatches | [final_0a564ba.txt](verif/results/final_0a564ba.txt) |
| Random programs compared with Spike, traps and vectored interrupts included | simulation | 2,200,000 instructions, no difference beyond those the specification allows | [spike_lockstep.txt](verif/results/spike_lockstep.txt) |
| `SECURE=1`: random Machine- and User-mode programs with PMP and Smepmp rules compared with Spike | simulation | 2,359,228 instructions, no difference beyond those the specification allows | [spike_lockstep.txt](verif/results/spike_lockstep.txt) |
| The decoding errors of the previous release and 15 other bugs, planted one at a time | simulation | 19 of 19 found by the comparison with Spike | [spike_lockstep.txt](verif/results/spike_lockstep.txt) |
| Divider unit against C arithmetic (unit unchanged since `94d27e5`) | simulation | 8,000,400 divides, 0 wrong | [final_94d27e5.txt](verif/results/final_94d27e5.txt) |
| `riscv-formal`, `SECURE=0` | formal | 110 of 110 within 10 cycles (24 for `liveness`) | [formal_secure0.txt](verif/results/formal_secure0.txt) |
| `riscv-formal`, `SECURE=1` | formal | 110 of 110 within 12 to 14 cycles (28 for `liveness`) | [formal_secure1.txt](verif/results/formal_secure1.txt) |
| PMP access faults, `SECURE=1` | formal | proven for any number of cycles with Smepmp unused; 20 of 20 planted faults found | [formal_pmp.txt](verif/results/formal_pmp.txt) |
| CoreMark and Dhrystone at 105 MHz, `SECURE=0` | board | validated | [results](fpga/arty_bench/results/) |

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **Microarchitecture** | Exact instruction decode and execution without illegal traps on valid instructions; trap `mcause=2` on unsupported opcodes. | Verilator / Icarus Verilog RTL simulation | Self-checking programs end with their PASS verdict. | **PASS** |
| **Instruction Latency** | Cycle counts as listed in section 5. | Derived from the RTL and simulated benchmark cycle counts | n/a | **DOCUMENTED** |
| **Architectural Compliance** | Compliance with the ratified RISC-V specifications. | Upstream `riscv-tests` and the current RISC-V certification tests (`riscv-arch-test`) | Every executed test passes against the upstream reference signature (arch-test) or writes `1` to `tohost` (riscv-tests); skips and failures are listed in §3. | **PASS** |
| **RVFI Trace Check** | Step-by-step verification of architectural register and PC updates upon retirement. | RISC-V Formal Interface (RVFI) trace monitor (simulation) | Continuous assertion over the RVFI retirement trace during simulation. Bounded formal checks (`riscv-formal`) are listed in §3. | **PASS** |
| **In-System Run-Control** | Halt, single-step, resume, and inspect registers/memory via standard debugger without bus freeze. | RISC-V Debug Module (0.13) DTM/DM testbench | Halt, resume, single-step, register/CSR and memory access checks pass in simulation. No OpenOCD/GDB session yet. | **PASS** |
| **Negative Controls & Fault Injection** | A test that is made to fail on purpose must be reported as a failure. | Directed fault injection testbenches | Each negative control is detected (corrupted test fails; protection violations trap with the expected `mcause`). | **PASS** |
| **FPGA Resource Characterization** | Logic utilization within platform resource budget on Xilinx Artix-7 100T. | Vivado / synthesis characterization | Synthesis utilization (LUT, FF, DSP, BRAM) fits the target device. | **PASS** |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

The core repository includes an automated regression harness (`./run_tests.sh`) that compiles all testbenches, runs full simulation passes, and validates exit codes and PASS/FAIL verdict lines against `tests/expected.txt`:

| Test Target / Script | Testing Requirement | What It Tests | Observed Result / Values | Exit Code | Status |
| :--- | :--- | :--- | :--- | :---: | :---: |
| `build.sh:sim` | **Smoke program** | ALU, control flow, memory and traps on the SoC test bench | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:cosim` | **Co-simulation** | Retired instructions of the smoke program against a reference | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:rvfi` | **RVFI trace** | Consistency of the retirement trace, with a negative control | 2 PASS line(s) | `0` | **PASS** |
| `build.sh:debug` | **Debug module** | Halt, resume, single step, register and memory access over JTAG | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:trigger` | **Triggers** | Execution breakpoints and data watchpoints (`mcontrol6`) | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:irq` | **Interrupts** | Interrupts enabled by a CSR write or `MRET`, `FENCE.I`, vectored traps, an idle loop, debug halt and single step | 9 PASS line(s) | `0` | **PASS** |
| `build.sh:trigprio` | **Trigger priority** | 58 runs: triggers against exceptions, a pending interrupt, CSR writes and `MRET` of the same instruction, in M- and U-mode, for both trigger actions | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:undef` | **Undefined codes** | 62 undefined codes next to `ECALL`, `EBREAK`, `MRET`, `WFI`, the CSR instructions and the fences must trap, the defined ones must work; default core, `SECURE=1` in M- and U-mode | 4 PASS line(s) | `0` | **PASS** |
| `build.sh:priv` | **Privileged architecture** | 18 programs: U-mode, PMP, Smepmp, vectored traps, `WFI` with `TW` | 19 PASS line(s) | `0` | **PASS** |
| `build.sh:axi` | **AXI4-Lite bridge** | The standalone bridge module | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:ecc` | **ECC register file** | The standalone SECDED register file, which the core does not use | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:fpga` | **FPGA top** | The Arty A7 design in simulation, UART output checked | 1 PASS line(s) | `0` | **PASS** |
| `build.sh:rtos` | **FreeRTOS** | Queue, semaphore and preemption; the demo must stall with the tick disabled | 4 PASS line(s) | `0` | **PASS** |

---

## 3. RISC-V ISA and Architecture Test Suites

RTL simulation (Verilator) of the final RTL, commit `0a564ba`, in both configurations.

| Suite | `SECURE=0` | `SECURE=1` |
| :--- | :---: | :---: |
| **Certification tests**, `riscv-arch-test` `ff048d2`, expected results from Sail 0.17.1 | **188/188** | **268/268** |
| **`riscv-tests`** `d11abcf` (rv32ui, um, ua, uc, uzba, uzbb, uzbc, uzbs, uzicond, uzcb, mi) | 111/113 | 112/113 |
| **Random lockstep** of Machine-mode programs against an independent instruction-set model | 2,000,000 instructions, 0 mismatches | 2,000,000 instructions, 0 mismatches |

Failing `riscv-tests`, both because of a feature the configuration does not have:

- `rv32mi/zicntr` (both configurations): the optional user-level counters `cycle` and `instret` (Zicntr) are not implemented; reading them raises an illegal-instruction exception. The machine counters `mcycle` and `minstret` are.
- `rv32mi/pmpaddr` (`SECURE=0` only): there is no PMP in this configuration.

**Divider:** 8,000,400 divides and remainders on the unit alone, random and corner cases, compared with C arithmetic: 0 wrong, 2 to 19 cycles.

**Decoding errors of the previous release:** up to commit `61c1514` reserved codes were executed: `ECALL`, `EBREAK`, `MRET` and `WFI` with a non-zero `rd` or `rs1` field as the instruction itself, `SYSTEM` with `funct3` = 4 as a CSR access, `MISC-MEM` with `funct3` = 2 to 7 as a fence. The specification leaves the behaviour of reserved codes open; Spike traps them, and the core now does too: they raise an illegal-instruction exception. The directed test `build.sh undef` fails on the old RTL and passes on the new one.

Per-extension counts: [verif/results/](verif/results/). 
**Formal checks** (RTL `0a564ba`, results in [verif/results/](verif/results/)):

| Check | Result |
| :--- | :--- |
| `SECURE=0`: consistency, RV32IMC, bit manipulation, `liveness` | 7/7, 70/70, 32/32, 1/1; 10 cycles from reset, 24 for `liveness` |
| `SECURE=1`: an access fault is reported only when the PMP rules deny the access; a denied access always traps or enters Debug Mode, and never reaches the bus or a register | proven for any number of cycles, assuming `mseccfg` stays 0 (Smepmp unused); 20 of 20 planted faults found |
| `SECURE=1`: consistency, RV32IMC, bit manipulation, `liveness` | 7/7, 70/70, 32/32, 1/1; 12 cycles from reset for instructions, 14 for consistency, 28 for `liveness`. A checked instruction that ends in a PMP access fault is excluded; the proof above covers it |

A bounded check means that no counterexample exists within that many cycles; it is not a proof. Divider arithmetic is replaced by a stand-in in these checks.

---

## 4. Benchmark Characterization & Measured Performance Values

All performance numbers reported below represent **measured execution values** taken from runs on the Digilent Arty A7-100T FPGA. Workloads not implemented in the repository repertoire are explicitly marked as *Not in bare-metal test repertoire*:

### Current core (FPGA, Arty A7-100T, 105 MHz, RTL commit `0a564ba`)

| Benchmark | Flags (GCC 14.2, `rv32im_zicsr`, `ilp32`) | Score |
| :--- | :--- | :---: |
| **CoreMark 1.0** | `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2` | **3.658 CoreMark/MHz** (384.2 CoreMark) |
| **Dhrystone 2.1** (1,000,000 runs) | `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2` | **1.724 DMIPS/MHz** (181.1 DMIPS) |

Benchmark SoC, firmware sources and board logs: `fpga/arty_bench/`. The previous version scored 3.600 CoreMark/MHz at 40 MHz (144.0 CoreMark).

### 1. Workload Scope & Repertoire Disclosures

| Workload Domain | Candidate Benchmark | Status in Repository Repertoire | Architectural Context |
| :--- | :--- | :---: | :--- |
| **Memory Streaming** | STREAM (Copy, Scale, Add, Triad) | *Not in Bare-Metal Repertoire* | No standalone bare-metal memory streaming harness in repository; bus bandwidth governed by synchronous memory bus interface. |
| **Edge Machine Learning** | MLPerf Tiny (Keyword Spotting) | *Not in Bare-Metal Repertoire* | No bare-metal neural network inference runtime packaged in repository; INT8 matrix operations execute via standard integer arithmetic / dot-product coprocessor where present. |
| **Digital Signal Processing** | DSP (FIR Filter, IIR Biquad, Radix-2 FFT) | *Not in Bare-Metal Repertoire* | No standalone DSP testbench packaged in repo; MAC operations verified via ALU/hardware multiplier testbenches. |
| **Cryptographic Security** | Symmetric / Hash Acceleration (AES, SHA-256) | *Not in Bare-Metal Repertoire* | Cryptographic algorithms execute as software routines using standard integer instruction set. |

---

## 5. Per-Instruction Latencies & Pipeline Hazard Budgets

| Instruction / Hazard Category | Architectural Latency Budget | Observed Execution Latency | Bypass / Resolution Mechanism | Status |
| :--- | :--- | :--- | :--- | :---: |
| **Integer ALU & Shifts** | `1.00 cyc` | `1.00 cyc` | Single-cycle execution datapath | **PASS** |
| **RAW Dependent ALU Chain** | `1.00 cyc (Bypassed)` | `1.00 cyc` | Operand forwarding from EX/MEM and MEM/WB results into EX | **PASS** |
| **Upper Immediate (LUI, AUIPC)** | `1.00 cyc` | `1.00 cyc` | Single-cycle decode/execute datapath | **PASS** |
| **Conditional Branch (Fall-Through)** | `1.00 cyc` | `1.00 cyc` | Zero-bubble fall-through execution | **PASS** |
| **Conditional Branch (Taken)** | `1 cyc` predicted, `2` on a BTB miss, `4` mispredicted | by design, not measured per instruction | BTB + gshare in IF, late prediction in ID, registered redirect from EX | **PASS** |
| **Unconditional Jump (JAL, JALR)** | `1 cyc` predicted, `2` on a BTB miss (JAL, return), `4` mispredicted | by design, not measured per instruction | BTB in IF; JAL and returns (RAS) redirect from ID on a BTB miss | **PASS** |
| **Load Throughput (0-wait SRAM)** | `1.00 cyc` | `1.00 cyc` | Synchronous read: address from EX, data in MEM | **PASS** |
| **Load-Use Data Hazard** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | One-cycle load-use interlock stall, then forwarding | **PASS** |
| **Store Throughput** | `1.00 cyc` | `1.00 cyc` | Store issued from EX over the data-memory port; no store buffer | **PASS** |
| **CSR Read / Write Access** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | CSR file (`five_sipp_esr_csr`) accessed in EX, Zicsr | **PASS** |
| **Hardware Multiplier** | `DSP backed` | `DSP backed` | Pipelined: partial products registered in EX, summed in MEM; a dependent instruction waits one cycle | **PASS** |
| **Hardware Divider / Remainder** | `2 - 19 cyc` from start to result | by design, not measured per instruction | Restoring divider, two quotient bits per cycle, dividend aligned to the divisor first | **PASS** |

### Microarchitectural Disclosures & Pipeline Hazards

- **Pipeline Forwarding & Hazards:** Load-use single cycle interlock, EX/MEM and MEM/WB operand forwarding into EX, branch/JAL/JALR resolved in EX with a registered redirect, three bubbles on misprediction (512-entry gshare, 128-entry BTB, return address stack).

---

## 6. Physical FPGA Implementation & Resource Characterization (Digilent Arty A7-100T)

> Core alone (default configuration), from the 105 MHz implementation of the benchmark design. RTL commit `0a564ba`.

Synthesized and characterized with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`):

| Resource Metric | Hardware Allocation | Utilization Details | Fits Target |
| :--- | :---: | :--- | :---: |
| **Slice LUTs** | **5,174** | 4,920 Logic, 254 Memory LUTs / LUTRAM | **PASS** |
| **Flip-Flops (Registers)** | **1,933** | Dedicated sequential registers | **PASS** |
| **DSP Slices (DSP48E1)** | **4** | Dedicated DSP hardware multiply/accumulate blocks | **PASS** |
| **Block RAM (BRAM)** | **0** | Embedded Block RAM allocation | **PASS** |
| **Total LUT Utilization** | **8.2%** | Percentage of available Artix-7 100T resources | **PASS** |

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Negative Control Verification:** Corrupted `rv32ui/add` test 2 caught with tohost=5 in both default and secure configurations.

---

## 8. Reproducibility

The regression in section 2 runs from this repository:

```bash
./run_tests.sh
```
The architecture tests, `riscv-tests` and `riscv-formal` come from their own repositories at the commits named above. [fpga/arty_bench/](fpga/arty_bench/) reproduces the board scores.
