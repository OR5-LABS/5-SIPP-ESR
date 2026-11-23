<div align="center">

# 5-SIPP-ESR

**A 5-Stage, In-Order RV32IMACB RISC-V Processor Core with M/U Privilege & FreeRTOS BSP**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr_Zbc-blue" alt="Extensions"/>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

---

**5-SIPP-ESR** is a high-efficiency, synthesizable 32-bit RISC-V processor core implementing the **RV32IMAC** instruction set architecture with the ratified **`B`** bit-manipulation extension (`Zba`, `Zbb`, `Zbs`), **`Zbc`** carry-less multiply, and **`Zicsr`** (`RV32IMACB_Zicsr_Zbc`). Engineered as an in-order 5-stage pipeline, 5-SIPP-ESR balances high performance with low area, targeting embedded control planes, real-time control, IoT edge devices, and FPGA soft-core deployments.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMACB_Zicsr_Zbc` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) with full forwarding |
| **Privilege Modes** | Machine (M); Machine + User (U) in `SECURE` configuration |
| **Branch Prediction** | 256-entry gshare predictor, 64-entry BTB, and hardware RAS |
| **Memory Protection** | 8-region PMP with Smepmp (`mseccfg`: `MML`, `MMWP`, `RLB`) |
| **Reliability** | SECDED (39, 32) ECC register file module (unit-tested) |
| **Debug & Triggers** | RISC-V External Debug via JTAG (0.13 spec, DTM + DM) + Sdtrig hardware triggers |
| **Bus Interfaces** | Native memory bus + drop-in AXI4-Lite master bridge |
| **RTOS Support** | Turnkey FreeRTOS port with preemptive multitasking and context switching |
| **Arch Compliance** | Official `riscv-tests` (217 passed across Default and SECURE builds) |
| **Target FPGA** | Artix-7 100T (Digilent Arty A7-100T) |

---

## Features

- **5-Stage Pipeline**: Single-issue `IF → ID → EX → MEM → WB` execution with full operand forwarding and hazard detection.
- **Complete Standard Extension Coverage**: Implements `I` (base integer), `M` (hardware multiply/divide), `A` (atomic memory operations), `C` (compressed instructions), `Zicsr`, the ratified `B` extension (`Zba`, `Zbb`, `Zbs`), and `Zbc` carry-less multiply.
- **Dynamic Branch Prediction**: Advanced hybrid predictor featuring a 256-entry gshare pattern history table, a 64-entry Branch Target Buffer (BTB), and a Return Address Stack (RAS) for function returns.
- **Privilege & Security (`SECURE` Build)**:
  - Machine (M) and User (U) privilege levels with user-level trap delegation.
  - 8-region Physical Memory Protection (PMP) with **Smepmp** enforcement: Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), and Rule-Lock Bypass (`RLB`).
  - PMP enforcement covers instruction fetches, loads, stores, and atomic memory operations.
- **Misaligned Memory Support**: Native hardware unaligned load/store handling.
- **Hardware Debug & Triggers**:
  - RISC-V External Debug Module (0.13 specification, `dmstatus.version = 2`) over JTAG DTM supporting halt, resume, register/CSR access, and single-step execution.
  - **Sdtrig** hardware execution breakpoints and data watchpoints using standard `mcontrol6` format.
- **Interconnect & RTOS Integration**: Native tightly-coupled memory port, drop-in AXI4-Lite master bridge, and fully validated FreeRTOS port.

---

## Resource Utilization

Synthesis and implementation were performed using **AMD Vivado 2023.2** targeting the **Xilinx Artix-7 100T** FPGA (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Component / Target | Slice LUTs | Logic LUTs | LUTRAM | Registers (FF) | DSP48E1 | Block RAM (RAMB36) | Timing Slack (WNS) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **5-SIPP-ESR Core (OOC)** | **6,743** (10.6%) | 6,599 | 144 | **2,442** (1.9%) | **12** (5.0%) | 0 (0.0%) | Evaluated @ 50 MHz |
| **5-SIPP-ESR Reference SoC** | **6,840** (10.8%) | 6,696 | 144 | **2,488** (2.0%) | **12** (5.0%) | **16** (11.8%) | **+5.119 ns** @ 25 MHz |

- **SoC Subsystem Includes**: 5-SIPP-ESR Core, 64 KB dual-port BRAM memory subsystem, Memory-Mapped CLINT Timer, 115200 Baud UART, and GPIO peripheral controllers.
- **Achievable Frequency**: Timing passes comfortably at 25 MHz with `+5.12 ns` positive slack on Artix-7 speed grade -1 (the +5.119 ns slack implies an $F_{\text{max}}$ of ~28.7 MHz).

---

## Benchmark Metrics

Measured across industry-standard embedded benchmarks in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon.

| Benchmark | Platform | Result |
| :--- | :--- | :--- |
| **CoreMark 1.0** (1,000 iterations) | Verilator (50 MHz eq.) | **2.02 CoreMark/MHz** (494,065,219 cycles, CRC-validated) |
| **CoreMark 1.0** (1,000 iterations) | FPGA (Arty A7 @ 50 MHz) | **2.41 CoreMark/MHz** (414,036,000 cycles) |
| **Dhrystone 2.1** (2,000,000 runs) | FPGA (Arty A7 @ 25 MHz) | **1.602 DMIPS/MHz** (70,422 Dhrystones/sec, 40.08 DMIPS) |
| **Embench IoT** (19 workloads) | FPGA (Arty A7 @ 25 MHz) | **0.97 Geomean/MHz** (4,169,664 geomean cycles) |

```bash
# Run CoreMark in Verilator simulation (10 iterations / 1,000 iterations)
cd coremark && ./run_coremark_10.sh
./run_coremark.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Run Embench IoT suite
cd embench && ./run_embench.sh

# Run benchmarks on physical Arty A7 FPGA
./coremark/run_coremark_arty.sh
./dhrystone/run_dhrystone_arty_a7.sh
```

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Primary cycle-accurate simulation and verification engine |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) for AXI, ECC, and RTOS suites |
| **Python** | 3.10 or later | Test-program builders, co-simulation, and report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers standard workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile Verilator simulator + run self-checking smoke program
make bench        # run CoreMark and Dhrystone 2.1 benchmarks
make coremark     # run CoreMark 1.0 benchmark (Verilator simulation)
make dhrystone    # run Dhrystone 2.1 benchmark (Verilator simulation)
make cosim        # lock-step co-simulation against golden Python RV32IM model
make rvfi         # check RISC-V Formal Interface invariants on retirement
make debug        # test JTAG Debug Module (halt, resume, GPR/CSR access, stepping)
make trigger      # verify Sdtrig hardware breakpoints and watchpoints
make priv         # run SECURE config tests (M/U privilege, PMP, Smepmp MML)
make axi          # test AXI4-Lite master bridge against slave-memory BFM
make ecc          # unit-test the standalone SECDED ECC register file module
make fpga         # simulate the FPGA SoC (UART banner + LED blink)
make rtos         # build and run preemptive FreeRTOS multitasking test
make isa          # official riscv-tests ISA suites on default + SECURE cores
make test         # run all regression entries against tests/expected.txt
make clean        # clean simulation artifacts and build directories
make help         # display target help
```

### All `build.sh` actions

```bash
./build.sh sim         # compile Verilator simulator + run self-checking smoke program
./build.sh cosim       # lock-step co-simulation against golden Python RV32IM model
./build.sh rvfi        # check RISC-V Formal Interface invariants on retirement
./build.sh debug       # test JTAG Debug Module (halt, resume, GPR/CSR access, stepping)
./build.sh trigger     # verify Sdtrig hardware breakpoints and watchpoints
./build.sh axi         # test AXI4-Lite master bridge against slave-memory BFM
./build.sh priv        # run SECURE config tests (M/U privilege, PMP, Smepmp MML)
./build.sh ecc         # unit-test the standalone SECDED ECC register file module
./build.sh fpga        # simulate the FPGA SoC (UART banner + LED blink)
./build.sh rtos        # build and run preemptive FreeRTOS multitasking test
./build.sh clean       # clean simulation artifacts and build directories
./run_isa.sh           # official riscv-tests ISA suites on default + SECURE cores
./run_tests.sh         # run all regression entries against tests/expected.txt
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its expected `PASS` verdict.

### What each test covers

| Entry | What it checks | Result |
| :--- | :--- | :--- |
| `build.sh sim` | Self-checking smoke program on the SoC | **PASS** |
| `build.sh cosim` | Lock-step co-simulation against golden RV32IM model (142 retires) | **PASS** |
| `build.sh rvfi` | RVFI invariants on every retirement (142 checked) | **PASS** |
| `build.sh debug` | JTAG Debug Module: halt, GPR/CSR access, resume, single-step | **PASS** |
| `build.sh trigger` | Sdtrig execute breakpoint + store watchpoint, with negative controls | **PASS** |
| `build.sh priv` | SECURE core: 13 directed M/U privilege, PMP, Smepmp MML, and user-trap tests | **PASS (13/13)** |
| `build.sh axi` | AXI4-Lite master bridge against a slave-memory BFM (Icarus) | **PASS** |
| `build.sh ecc` | SECDED register file: single-bit correct, double-bit detect (Icarus) | **PASS** |
| `build.sh fpga` | FPGA SoC simulation: UART banner + LED blink | **PASS** |
| `build.sh rtos` | FreeRTOS queue/semaphore/preemption transcript + negative control | **PASS** |
| `run_isa.sh` | Official riscv-tests, default + SECURE cores, with corrupted-test control | **PASS (217 passed)** |
| `coremark/run_coremark_10.sh` | CoreMark, 10 iterations, results validated | **PASS** |

Recorded baseline results are maintained in `tests/expected.txt`.

---

## RISC-V Architectural Compliance

5-SIPP-ESR is verified against the official **Berkeley ISA suites** (`riscv-tests`) across both default and `SECURE` core configurations:

```bash
./run_isa.sh           # runs official riscv-tests on default and SECURE configurations
```

| Suite | Default Core | `SECURE` Core | Result |
| :--- | :---: | :---: | :---: |
| `rv32ui` (Base User Integer) | 42 / 42 | 42 / 42 | **PASS** |
| `rv32um` (Multiply & Divide) | 8 / 8 | 8 / 8 | **PASS** |
| `rv32ua` (Atomic Operations) | 10 / 10 | 10 / 10 | **PASS** |
| `rv32uc` (Compressed Instructions) | 1 / 1 | 1 / 1 | **PASS** |
| `rv32uzba` (Bitmanip Address Gen) | 3 / 3 | 3 / 3 | **PASS** |
| `rv32uzbb` (Bitmanip Base) | 18 / 18 | 18 / 18 | **PASS** |
| `rv32uzbc` (Carry-less Multiply) | 3 / 3 | 3 / 3 | **PASS** |
| `rv32uzbs` (Single-bit Operations) | 8 / 8 | 8 / 8 | **PASS** |
| `rv32mi` (Machine-Mode Privilege) | 15 / 15 (1 skipped*) | 16 / 16 | **PASS** |
| **Total Passed** | **108 passed, 1 skipped** | **109 passed** | **217 / 217 PASS** |

*\*Note: `rv32mi/pmpaddr` is skipped on the default core which lacks PMP, and runs and passes on the `SECURE` core.*

---

## Privilege Architecture & FreeRTOS Integration

5-SIPP-ESR features a robust dual-privilege architecture and turnkey operating system support:

### 1. Build-Time Configurations

| Feature | Default Configuration | `SECURE` Configuration (`five_sipp_esr_core #(.SECURE(1))`) |
| :--- | :--- | :--- |
| **Privilege Modes** | Machine (`M`) | Machine (`M`) + User (`U`), with user-level trap delegation |
| **PMP Unit** | None (Flat physical memory) | 8-Region PMP + Smepmp (`mseccfg`: `MML`, `MMWP`, `RLB`) |
| **Register File** | Standard 32x32-bit Dual-Read Single-Write | Standard (SECDED ECC unit module available) |
| **Target Application** | Microcontrollers, high-speed soft cores | Secure enclaves, isolated tasks, safety-critical systems |

- **Physical Memory Protection (PMP)**: 8 configurable regions supporting TOR (Top of Range), NA4, and NAPOT addressing modes.
- **Smepmp Enforcement**: Machine Mode Lockdown (`MML`) makes locked PMP rules immutable and enforces user isolation, while Whitelist Policy (`MMWP`) implements a default-deny memory access paradigm.

### 2. FreeRTOS Port & Preemption Verification

5-SIPP-ESR includes a validated FreeRTOS Board Support Package (BSP) in `rtos/`:
- **Preemptive Context Switching**: Timer interrupts generated by the memory-mapped CLINT trigger context swaps with registers preserved across thread boundaries.
- **Task Isolation**: Tasks run with separated stack allocations and communicate via FreeRTOS queues and binary semaphores.
- **Automated RTOS Regression**: Verified via `./build.sh rtos`, checking queue passing, task starvation prevention, and negative control verification when timer ticks are disabled.

---

## Repository Layout

```
5-SIPP-ESR/
├── Makefile                    top-level Makefile entry point
├── build.sh                    unified build and test driver
├── run_tests.sh                regression driver against tests/expected.txt
├── run_isa.sh                  official riscv-tests ISA test runner
├── rtl/                        synthesizable SystemVerilog source
│   ├── five_sipp_esr_core.sv   5-stage pipeline top, forwarding, branch predictor
│   ├── five_sipp_esr_soc.sv    minimal SoC top (Core, IMEM/DMEM, CLINT, UART)
│   ├── five_sipp_esr_axi_lite.sv AXI4-Lite master bridge
│   ├── five_sipp_esr_uart.sv   8N1 UART peripheral controller
│   ├── five_sipp_esr_trigger.sv Sdtrig hardware breakpoint & watchpoint engine
│   ├── five_sipp_esr_debug.sv  RISC-V External Debug Module and DTM
│   └── common/                 reusable datapath leaf modules
│       ├── five_sipp_esr_pkg.sv  architectural package (opcodes, CSRs, types)
│       ├── five_sipp_esr_alu.sv  ALU + 'B' bit-manipulation
│       ├── five_sipp_esr_muldiv.sv multi-cycle hardware multiplier and divider
│       ├── five_sipp_esr_regfile.sv 32-entry dual-read single-write register file
│       ├── five_sipp_esr_regfile_ecc.sv SECDED ECC-protected register file
│       ├── five_sipp_esr_csr.sv  Control & Status Register file
│       ├── five_sipp_esr_pmp.sv  8-region Physical Memory Protection checker
│       ├── five_sipp_esr_rvc.sv  RVC compressed instruction decompressor
│       ├── five_sipp_esr_decode.sv instruction decode unit
│       ├── five_sipp_esr_immgen.sv immediate value generator
│       └── five_sipp_esr_branch.sv branch condition comparator
├── tb/                         testbenches (Smoke, RVFI, Debug, AXI, Triggers, Priv)
├── fpga/                       Digilent Arty A7-100T board synthesis & constraints
├── rtos/                       FreeRTOS port, BSP, and automated preemption test
├── coremark/                   bare-metal CoreMark benchmark harness & run scripts
├── dhrystone/                  bare-metal Dhrystone 2.1 benchmark harness & run scripts
├── embench/                    official Embench IoT benchmark suite harness
├── programs/                   Python hex generators for directed tests
├── sw/                         firmware sources, CRT0 startup, and memory generators
├── tools/                      golden RV32IM ISA model and lock-step co-simulation
├── tests/                      recorded results checked by run_tests.sh (expected.txt)
├── docs/                       complete documentation site (MkDocs)
└── third_party/
    └── riscv-tests/            vendored official riscv-tests (BSD)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
