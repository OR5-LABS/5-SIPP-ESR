# Configuration Reference

5-SIPP-ESR is configured at build time. The main switch is the `SECURE`
parameter of `five_sipp_esr_core`.

## Configurations

| Configuration | Privilege | PMP / Smepmp | Register file | Use case |
|---------------|-----------|------------|---------------|----------|
| **Default** (`SECURE = 0`) | Machine only | — | standard | smaller area |
| **`SECURE = 1`** | Machine + User | 8-region PMP + Smepmp | standard | isolation |

Enable the secure configuration with the RTL parameter:
`five_sipp_esr_core #(.SECURE(1))`. The reference SoC `five_sipp_esr_soc` and the
`fpga/arty_a7` design use the default configuration.

## Always present

- 5-stage in-order pipeline (IF/ID/EX/MEM/WB) with forwarding + load-use interlock
- RV32IMAC, `B` (Zba/Zbb/Zbs), Zbc, Zicond, Zcb, Zicsr, Zifencei
- gshare + BTB + RAS branch predictor (can be turned off with `BPRED = 0`)
- hardware misaligned load/store
- machine-mode traps and interrupts (timer, software, external)
- two hardware debug triggers (`mcontrol6`)
- debug port for the Debug Module (`five_sipp_esr_debug`: JTAG DTM + DM, connected in the reference SoC)
- native memory interface

## Optional / configurable

| Feature | How | Notes |
|---------|-----|-------|
| User mode | `SECURE = 1` | M/U privilege |
| User-trap delegation | `SECURE = 1` and `USER_TRAPS = 1` | off by default; follows the `N` draft |
| PMP + Smepmp | `SECURE = 1` | 8 regions, TOR/NA4/NAPOT, `mseccfg` |
| Predictor size | `BHT_BITS` (9), `BTB_BITS` (7), `GHR_BITS` (4) | 512 counters, 128 targets, 4 bits of history |
| Reset address | `RESET_PC` (0) | |
| FreeRTOS | `rtos/` | demo with preemptive tasks; the kernel is downloaded on first use |

## Build-driver targets

| Target | Meaning |
|--------|---------|
| `sim` | compile + smoke (default) |
| `cosim` | + comparison with a Python RV32IM model |
| `rvfi` | RVFI self-check |
| `debug` | JTAG / Debug-Module self-check |
| `trigger` | hardware breakpoint / watchpoint self-check |
| `trigprio` | triggers against exceptions, interrupts, CSR writes and `MRET` |
| `irq` | interrupts, vectored traps, debug halt and single step |
| `undef` | undefined `SYSTEM` and `MISC-MEM` codes |
| `axi` | AXI4-Lite bridge test |
| `ecc` | unit test of the SECDED register file |
| `fpga` | simulation of the FPGA bring-up SoC |
| `priv` | `SECURE = 1`, `USER_TRAPS = 1`: M/U privilege, PMP, Smepmp and user-trap delegation tests |
| `rtos` | FreeRTOS preemptive multitasking demo |
| `clean` | remove build artifacts |

See [Getting Started](getting-started.md) to run them.
