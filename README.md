<div align="center">

# 5-SIPP-ESR

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr%20%2B%20Zbc-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IMACB** core written in SystemVerilog. Built around a 5-stage in-order pipeline with full operand forwarding, dynamic branch prediction, and optional `SECURE` M/U-mode PMP isolation, it targets embedded control planes, real-time RTOS workloads, and FPGA soft-core deployments.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMACB_Zicsr_Zifencei_Zbc_Zicond_Zcb` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) with full forwarding |
| **Branch Prediction** | 512-entry gshare + 128-entry BTB + 8-entry RAS |
| **Privilege Modes** | Machine (M); optional User (U) in `SECURE` configuration |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability** | SECDED (39, 32) register file as a separate, unit-tested module; **the core does not use it yet** |
| **Bus Interfaces** | Synchronous-read memory ports (address one cycle before data, no wait states). The AXI4-Lite bridge is a standalone module: the core has no wait input, so it cannot be connected yet |
| **Debug & Triggers** | RISC-V External Debug via JTAG (debug spec 0.13, DTM + DM) + `Sdtrig` |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **5-Stage Pipelined Execution:** Single-issue `IF → ID → EX → MEM → WB` execution with full operand forwarding and hazard detection
- **Full Standard Extension Coverage:** Complete support for `I`, `M`, `A`, `C`, `B` (`Zba`/`Zbb`/`Zbs`), `Zbc`, `Zicond`, `Zcb`, `Zicsr`, and `Zifencei`
- **Dynamic Branch Prediction:** 512-entry gshare pattern history table, 128-entry BTB, and 8-entry return address stack
- **Two-Tier Trust Model (`SECURE` Build):** Optional `SECURE` build adds User privilege mode, an 8-region Physical Memory Protection (PMP) unit with **Smepmp** (`MML`, `MMWP`, `RLB`), with instruction, load and store checks. User-level trap delegation (the withdrawn `N` draft) is a separate option, off by default
- **Hardware-Resolved Misalignment:** Unaligned loads and stores are handled natively in hardware
- **RISC-V External Debug & Triggers:** JTAG DTM + Debug Module (0.13 spec) and `Sdtrig` (`mcontrol6`) execution breakpoints and data watchpoints
- **Real-Time Ready:** Turnkey FreeRTOS port with preemptive multitasking and context switching
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, simulated with Verilator and Icarus Verilog and run on the Digilent Arty A7-100T

---

## Resource Utilization

Implemented with **AMD Vivado 2023.2** on the **Arty A7-100T** (`xc7a100tcsg324-1`, slowest speed grade) at 105 MHz, timing met (WNS +0.012 ns, WHS +0.048 ns).

| Configuration | LUTs | Registers | BRAM | DSP |
| :--- | :---: | :---: | :---: | :---: |
| **Core, default** (`RV32IMACB`, M-mode) | 5,319 | 1,937 | 0 | 4 |
| Whole benchmark design (core, 96 KB RAM, UART) | 5,383 | 2,072 | 24 | 4 |

The `SECURE` configuration has not been implemented on the FPGA yet. Report: [implementation_105MHz.txt](fpga/arty_bench/results/implementation_105MHz.txt).

---

## Benchmark Metrics

Measured on the **Arty A7-100T** at 105 MHz (RTL commit `94d27e5`), code and data in on-chip block RAM, GCC 14.2.0, `rv32im_zicsr`.

| Benchmark | Score | At 105 MHz | Previous version, at 40 MHz |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0** (5,250 iterations, 13.7 s) | **3.658 CoreMark/MHz** | 384.2 CoreMark | 3.600 (144.0) |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.724 DMIPS/MHz** | 181.1 DMIPS | 1.678 (67.1 DMIPS) |

The CoreMark sources are the unmodified EEMBC files. Board output: [CoreMark](fpga/arty_bench/results/coremark_105MHz.uart.txt), [Dhrystone](fpga/arty_bench/results/dhrystone_105MHz.uart.txt). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Compiler flags are in tests.md; scores built with other flags or memory systems are not directly comparable.

Detailed results: **[tests.md](tests.md)**

---

## Verification

RTL commit `94d27e5`. All tests are simulations, except the two formal lines and the board.

| Test | Result |
| :--- | :--- |
| RISC-V certification tests | **188 of 188**; `SECURE=1` **268 of 268** |
| Random programs in lockstep with an instruction-set model | 2,000,000 instructions in each configuration, 0 mismatches |
| Upstream `riscv-tests` | 111 of 113; `SECURE=1` 112 of 113 |
| Divider alone against C arithmetic | 8,000,400 divides, 0 wrong |
| Bounded formal checks (`riscv-formal`), `SECURE=0` | 110 of 110 checks; no counterexample within 10 cycles from reset (24 for `liveness`) |
| Bounded formal checks, `SECURE=1` | 110 of 110 checks; 12 to 14 cycles from reset (28 for `liveness`) |
| Formal proof of the PMP access faults, `SECURE=1` | proven for any number of cycles, with Smepmp unused |
| Repository regression, FreeRTOS included | all 10 groups pass |
| Arty A7-100T | CoreMark and Dhrystone validated at 105 MHz (default configuration) |

Certification tests: `riscv-arch-test` `ff048d2` with expected results from the Sail model 0.17.1; only what the core declares is selected. The lockstep model is an independent instruction-set simulator written for this project. Failing `riscv-tests` need features the configuration does not have; each is listed in [tests.md](tests.md).

Not covered: the certification suite has no tests for Smepmp, triggers, debug and `USER_TRAPS=1`; the formal checks do not check divider arithmetic. The `SECURE` build has not been run on the board. Details and logs: [tests.md](tests.md), [verif/results/](verif/results/).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) for AXI, ECC, and RTOS |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling RTOS, SECURE tests, and FPGA firmware |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run self-checking smoke test
make debug        # JTAG DTM + RISC-V Debug Module verification
make trigger      # Sdtrig hardware breakpoints and watchpoints
make priv         # SECURE config: M/U privilege, PMP, Smepmp MML
make rtos         # FreeRTOS preemptive multitasking test
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh sim         # compile Verilator simulator + run smoke program
./build.sh cosim       # lock-step co-simulation against golden RV32IM model
./build.sh rvfi        # RISC-V Formal Interface trace self-check
./build.sh debug       # JTAG Debug Module verification
./build.sh trigger     # Sdtrig hardware breakpoints and watchpoints
./build.sh axi         # AXI4-Lite master bridge protocol validation
./build.sh priv        # SECURE config tests (M/U privilege, PMP, Smepmp MML)
./build.sh ecc         # SECDED register file unit test
./build.sh fpga        # FPGA SoC simulation (UART banner + LED blink)
./build.sh rtos        # FreeRTOS preemptive multitasking test
./build.sh clean       # remove build artifacts
./run_tests.sh         # full regression battery checked against tests/expected.txt
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its `PASS` verdict.

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Configuration Options

5-SIPP-ESR ships in two build-time configurations, selected by the `SECURE` RTL parameter (`five_sipp_esr_core #(.SECURE(1))`):

| Property / Feature | Default | SECURE |
| :--- | :--- | :--- |
| **Privilege Modes** | Machine (M) only | Machine (M) + User (U) |
| **Memory Protection** | — | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Target Use Case** | Smallest area footprint | Isolation, security, user-mode trap delegation |
| **`misa` U-bit** | Not set | Set (bit 20 = 1) |
| **Locked PMP Regions** | — | Enforced on Machine mode as well |

---

## Repository Layout

```
5-SIPP-ESR/
├── Makefile                    top-level build & test entry point
├── build.sh                    fine-grained simulation & test driver
├── run_tests.sh                automated regression runner (checks against tests/expected.txt)
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── five_sipp_esr_core.sv       5-stage pipeline, forwarding, branch predictor
│   ├── five_sipp_esr_soc.sv        minimal SoC wrapper (IMEM, DMEM, CLINT, UART)
│   ├── five_sipp_esr_axi_lite.sv   AXI4-Lite master bridge
│   ├── five_sipp_esr_uart.sv       8N1 UART peripheral
│   ├── five_sipp_esr_trigger.sv    Sdtrig hardware breakpoint & watchpoint engine
│   ├── five_sipp_esr_debug.sv      JTAG DTM + RISC-V Debug Module (0.13 spec)
│   └── common/                     shared leaf cells (ALU, MulDiv, RegFile, RegFile ECC,
│                                   CSR, PMP, RVC, Decode, ImmGen, Branch)
├── tb/                         testbenches (smoke, RVFI, debug, AXI, triggers, priv)
├── rtos/                       FreeRTOS port, BSP, and preemption verification
├── fpga/                       FPGA top-level SoC wrapper + Digilent Arty A7-100T XDC constraints
├── programs/                   test-program builders
├── sw/                         firmware, binary-to-hex utilities, bring-up tests
└── tools/                      golden Python ISA model + co-simulation driver
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
