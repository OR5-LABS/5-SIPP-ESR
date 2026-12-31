# Getting Started

## Prerequisites

- **Verilator 5** — the simulator for most tests.
- **Icarus Verilog 12+** (`iverilog` / `vvp`) — for `axi`, `ecc` and `rtos`.
- **Python 3.10+** — the test-program builders and the co-simulation driver.
- a **RISC-V GCC** toolchain (`riscv-none-elf-gcc`) for `irq`, `trigprio`, `undef`,
  `priv`, `fpga` and `rtos`.
- *(optional)* **Vivado** for the FPGA flows.

## Build and run the smoke test

```bash
./build.sh
```

Expected output (after the compiler messages):

```
[TB] Loading IMEM from: programs/build/smoke.hex
[TB] Reset released
[TB] tohost write: 0x00000001 at cycle ...
[TB] PASS
```

## The other test targets

| Command | What it does |
|---------|--------------|
| `build.sh` (default) | compile the core + SoC, run the self-checking smoke test |
| `build.sh cosim` | run smoke, then compare its retired instructions with a Python RV32IM model |
| `build.sh rvfi` | check the RVFI (RISC-V Formal Interface) trace of the smoke program |
| `build.sh debug` | JTAG / Debug-Module self-check (halt / register and memory access / resume / single-step) |
| `build.sh trigger` | hardware breakpoint / watchpoint self-check |
| `build.sh trigprio` | triggers against exceptions, interrupts, CSR writes and `MRET` |
| `build.sh irq` | interrupts, vectored traps, debug halt and single step |
| `build.sh undef` | undefined `SYSTEM` and `MISC-MEM` codes must trap |
| `build.sh axi` | AXI4-Lite master bridge, exercised against a slave-memory BFM |
| `build.sh ecc` | unit test of the SECDED register file |
| `build.sh fpga` | simulation of the FPGA bring-up SoC |
| `build.sh priv` | `SECURE` config: M/U privilege, PMP, Smepmp and user-trap delegation (`USER_TRAPS`) directed tests |
| `build.sh rtos` | build and run the FreeRTOS preemptive multitasking demo (downloads the kernel on first use) |
| `build.sh clean` | remove build artifacts |

`run_tests.sh` runs all of them and compares the results with `tests/expected.txt`.

## Next steps

- [Architecture](architecture.md) — the pipeline and datapath.
- [Instruction Set](isa.md) — supported extensions.
- [Verification](verification.md) — how the core is checked.
