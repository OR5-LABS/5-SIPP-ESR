<div align="center">

# 5-SIPP-ESR

**A 5-stage in-order RV32IMACB core with JTAG debug, hardware triggers and an optional User mode with PMP, for embedded systems and FPGA soft cores**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-5--stage%20in--order-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.66-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-105%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/5-SIPP-ESR/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/5-SIPP-ESR/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green" alt="License"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of 5-SIPP-ESR: five pipeline stages, triggers, memory protection and debug module](diagram.svg)

## Overview

5-SIPP-ESR issues one instruction per cycle, predicts branches and completes misaligned loads and stores in hardware. A Debug Module gives a JTAG debugger access to registers and memory. The `SECURE` parameter adds User mode and an 8-region PMP with Smepmp; its access checks are formally proven with `mseccfg` = 0.

| | |
| :--- | :--- |
| **ISA** | `RV32IMACB_Zicsr_Zifencei_Zbc_Zicond_Zcb` |
| **Pipeline** | 5 stages, in order, single issue (`IF` → `ID` → `EX` → `MEM` → `WB`) |
| **Branch prediction** | 512-entry gshare, 128-entry target buffer, 8-entry return stack |
| **Memory protection** | `SECURE`: 8-region PMP and Smepmp |
| **Privilege modes** | Machine; with `SECURE` also User |
| **Interrupts** | Timer, software, external; direct or vectored |
| **Memory interface** | Synchronous-read instruction and data ports |
| **Debug** | RISC-V External Debug 0.13 over JTAG, two `mcontrol6` triggers |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Bit manipulation:** Zba, Zbb, Zbs and Zbc, conditional operations with Zicond
- **Misaligned loads and stores** complete in hardware
- **Debug Module:** halt, resume, single step, register, CSR and memory access
- **Triggers:** execution breakpoints and data watchpoints, as an exception or as entry to Debug Mode
- **Event counters:** four programmable counters for branches, loads, stores and more
- **FreeRTOS:** board support and a preemptive demo
- **Standalone modules:** an AXI4-Lite master bridge and a SECDED register file, each with its own test bench
- **Plain SystemVerilog** without proprietary IP

## Performance

Measured on a Digilent Arty A7-100T with code and data in block RAM, default configuration, GCC 14.2.0. Sources and scripts: [fpga/arty_bench/](fpga/arty_bench/).

| Benchmark | Per MHz | At 105 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **3.659 CoreMark/MHz** | 384.2 CoreMark |
| CoreMark, `rv32imc` | **3.515 CoreMark/MHz** | 369.1 CoreMark |
| Dhrystone 2.1 | **1.725 DMIPS/MHz** | 181.1 DMIPS |

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| Resource | Value |
| :--- | :---: |
| Clock | 105 MHz |
| LUTs | 5,174 |
| Registers | 1,933 |
| DSP blocks | 4 |
| Block RAM | 0 |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`) | 188 / 188; `SECURE` 268 / 268 |
| Random programs against Spike | 4.6 million instructions, equal within the specification |
| Bounded formal checks (`riscv-formal`) | 110 / 110; `SECURE` 110 / 110 |
| PMP access checks (`SECURE`, `mseccfg` = 0) | proven for any number of cycles |
| Regression and FreeRTOS | 13 / 13 groups |

Full report: [tests.md](tests.md)

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.x (5.020 and 5.036 used) | Simulation |
| Icarus Verilog | 12.0 or later | `axi`, `ecc` and `rtos` tests |
| Python | 3.10 or later | Test program generators, co-simulation |
| RISC-V GCC | 13 or later | Assembly tests, FreeRTOS, benchmarks |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain outside `PATH`.

### Build and test

```bash
./build.sh sim       # build the simulator, run the smoke program
./build.sh cosim     # smoke program against a Python RV32IM model
./build.sh debug     # Debug Module over JTAG
./build.sh trigger   # breakpoints and watchpoints
./build.sh irq       # interrupts
./build.sh priv      # User mode, PMP, Smepmp
./build.sh rtos      # FreeRTOS demo (fetches the kernel on first use)
./run_tests.sh       # all 13 groups, compared with tests/expected.txt
./build.sh clean     # remove build results
```

## Parameters

Parameters of `five_sipp_esr_core`; the full list is in the [configuration reference](docs/configuration.md).

| Parameter | Default | Meaning |
| :--- | :---: | :--- |
| `SECURE` | 0 | 1 adds User mode, 8-region PMP and Smepmp |
| `USER_TRAPS` | 0 | 1 adds delegation of exceptions to User mode (`N` draft), with `SECURE` |
| `BPRED` | 1 | Branch predictor on |
| `BHT_BITS`, `BTB_BITS`, `GHR_BITS` | 9, 7, 4 | Predictor sizes |
| `RESET_PC` | 0 | Reset address |

## Repository Layout

```
5-SIPP-ESR/
├── rtl/             core, reference SoC, Debug Module, triggers, UART, AXI4-Lite bridge
├── rtl/common/      ALU, divider, decoder, CSRs, PMP, register files
├── tb/              test benches
├── programs/, sw/   test programs and FPGA firmware
├── tools/           Python RV32IM model and co-simulation
├── rtos/            FreeRTOS board support and demo
├── fpga/            arty_a7: bring-up design; arty_bench: benchmark SoC
├── verif/           architecture tests, random programs, formal checks
├── docs/            documentation pages
└── tests/           expected results of the regression
```

## Documentation

- [Test report](tests.md)
- [Getting started](docs/getting-started.md), [configuration](docs/configuration.md), [FPGA](docs/fpga.md)
- [Architecture](docs/architecture.md), [branch prediction](docs/branch-prediction.md), [instruction set](docs/isa.md)
- [CSRs](docs/csrs.md), [traps and interrupts](docs/traps-and-interrupts.md), [privilege and PMP](docs/privilege-and-security.md), [debug](docs/debug.md)
- [Memory map](docs/memory-map.md), [bus integration](docs/bus-integration.md)
- [Verification setup](verif/README.md)
- [Benchmark SoC and scripts](fpga/arty_bench/)

## License

[MIT License](LICENSE)
