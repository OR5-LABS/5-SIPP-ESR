<div align="center">

# 5-SIPP-ESR

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-2ea44f" alt="ISA"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.66-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-105%20MHz-0969da" alt="Artix-7 clock"/>
  <img src="https://img.shields.io/badge/Certification-268%2F268-2ea44f" alt="Certification"/>
  <img src="https://img.shields.io/badge/License-MIT-lightgrey" alt="License"/>
</p>

<p align="center">
  <a href="#performance">Performance</a> ·
  <a href="#verification">Verification</a> ·
  <a href="#build--test">Build &amp; Test</a> ·
  <a href="tests.md">Test report</a> ·
  <a href="https://or5.org">or5.org</a> ·
  <a href="https://www.linkedin.com/company/open-risc-v/">LinkedIn</a>
</p>

</div>

**A 5-stage embedded core with hardware isolation.** 5-SIPP-ESR combines RV32IMACB, dynamic branch prediction, JTAG debug and hardware triggers with an optional `SECURE` build whose PMP access checks are formally proven.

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

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Per MHz | at 105 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **3.658 CoreMark/MHz** | 384.2 CoreMark |
| Dhrystone 2.1 | **1.724 DMIPS/MHz** | 181.1 DMIPS |

Board logs: [fpga/arty_bench/results/](fpga/arty_bench/results/). Compiler flags: [tests.md](tests.md). To reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 105 MHz |
| LUTs | 5,319 |
| Registers | 1,937 |
| DSP blocks | 4 |
| Block RAM | 0 |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V certification tests (`riscv-arch-test`, Sail reference) | **188 / 188**; `SECURE=1` **268 / 268** |
| Random-instruction lockstep against a reference model | 2 million instructions per configuration, 0 mismatches |
| Bounded formal verification (`riscv-formal`) | **110 / 110** checks; `SECURE=1` **110 / 110** |
| PMP access faults, `SECURE=1` | proven for any number of cycles (Smepmp unused) |
| Divider against C arithmetic | 8 million divides, 0 errors |
| Upstream `riscv-tests` | 111 / 113; `SECURE=1` 112 / 113 |
| Regression and FreeRTOS suite | 10 / 10 groups |
| Hardware | CoreMark and Dhrystone validated on the Arty A7-100T, default configuration |

The full test report, with the versions, configurations and logs behind each result, is in [tests.md](tests.md).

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
