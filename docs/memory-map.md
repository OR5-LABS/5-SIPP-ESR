# Memory Map

The reference SoC (`rtl/five_sipp_esr_soc.sv`) wires the core to instruction and data
memory plus a small set of memory-mapped peripherals. The map is minimal.

| Region | Role |
|--------|------|
| **IMEM** | instruction memory, 64 KB at `0x0000_0000` (loaded from a `.hex` image via `+IMEM=`); data loads can read it, stores are ignored |
| **DRAM** | data memory, 64 KB at `0x8000_0000` |
| **CLINT** | core-local interruptor — `mtime` / `mtimecmp` (timer) + software-interrupt register, at the standard base `0x0200_0000` |
| **UART** | character-output console peripheral at `0x1000_0000` |
| **tohost** | test-completion handshake at `0x2000_0000` — a store of `1` signals PASS to the testbench |

## CLINT (timer)

The CLINT exposes a free-running `mtime` and a `mtimecmp` compare register.
When `mtime >= mtimecmp` the machine-timer interrupt (`mip.MTIP`) is raised.
This is the tick source used by the [FreeRTOS port](verification.md) and by the
timer-interrupt tests.

## UART

The UART has a transmitter and a receiver (8-N-1): writing a byte to its data register
sends a character, which the simulation also prints. It is the output of the RTOS demo and
of the bring-up firmware.

## Integrating your own map

The core has synchronous-read instruction and data ports, see
[Bus Integration](bus-integration.md); the SoC is just one way to wire it up. Memory sizes,
the DRAM base, the `tohost` address and the UART base are parameters of
`five_sipp_esr_soc.sv`; the CLINT address is fixed in the code.
