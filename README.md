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
| **ISA** | `RV32IMACB_Zicsr_Zbc` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) with full forwarding |
| **Branch Prediction** | 256-entry gshare + 64-entry BTB + RAS |
| **Privilege Modes** | Machine (M); optional User (U) in `SECURE` configuration |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability** | SECDED (39, 32) ECC-protected register file module |
| **Bus Interfaces** | Native memory port + AXI4-Lite master bridge |
| **Debug & Triggers** | RISC-V External Debug via JTAG (debug spec 0.13, DTM + DM) + `Sdtrig` |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **5-Stage Pipelined Execution:** Single-issue `IF → ID → EX → MEM → WB` execution with full operand forwarding and hazard detection
- **Full Standard Extension Coverage:** Complete support for `I`, `M`, `A`, `C`, `B` (`Zba`/`Zbb`/`Zbs`), `Zbc`, and `Zicsr`
- **Dynamic Branch Prediction:** 256-entry gshare pattern history table, 64-entry BTB, and hardware RAS
- **Two-Tier Trust Model (`SECURE` Build):** Optional `SECURE` build adds User privilege mode, an 8-region Physical Memory Protection (PMP) unit with **Smepmp** (`MML`, `MMWP`, `RLB`), and user-level trap delegation
- **Hardware-Resolved Misalignment:** Unaligned loads and stores are handled natively in hardware
- **RISC-V External Debug & Triggers:** JTAG DTM + Debug Module (0.13 spec) and `Sdtrig` (`mcontrol6`) execution breakpoints and data watchpoints
- **Real-Time Ready:** Turnkey FreeRTOS port with preemptive multitasking and context switching
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, tested on Digilent Arty A7-100T and verified across Icarus Verilog, Verilator, and Vivado

---

## Resource Utilization

> These figures were measured before the pipeline speed-up changes and have not been re-measured.

Synthesized and implemented using **AMD Vivado 2023.2** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **Default** (`RV32IMACB`, M-mode) | 6,842 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T** at 40 MHz, using a block-RAM benchmark SoC that is not part of this repository.

| Benchmark | Score | At 40 MHz | Previous core (simulation, same flags) |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | **3.600 CoreMark/MHz** | 144.0 CoreMark | 3.464 |
| **Dhrystone 2.1** (no inlining) | **1.678 DMIPS/MHz** | 67.1 DMIPS | 1.497 |

Compiler flags are listed in tests.md. These scores are not comparable with figures from other flags or memory setups.

Detailed results: **[tests.md](tests.md)**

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
