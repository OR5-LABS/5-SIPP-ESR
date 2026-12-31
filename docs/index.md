# 5-SIPP-ESR

**5-SIPP-ESR** is a **5-stage pipelined RV32IMAC** processor core with the **`B`**
bit-manipulation extension. It is tested in simulation against the RISC-V architecture
tests and, with random programs, against Spike; bounded formal checks cover the pipeline.
The [test report](https://github.com/OR5-LABS/5-SIPP-ESR/blob/main/tests.md) has all results.

It is meant for embedded use: microcontrollers, real-time controllers and FPGA soft
cores that want a branch predictor, debug and, as an option, memory protection.

## What you get

- **RV32IMAC** base, plus **`B`** (`Zba` / `Zbb` / `Zbs`), `Zbc`, `Zicond`, `Zcb`,
  `Zicsr` and `Zifencei`.
- A **5-stage in-order pipeline** (IF / ID / EX / MEM / WB) with forwarding and
  a one-cycle load-use interlock.
- A **dynamic branch predictor** — gshare direction predictor + BTB + return
  address stack.
- Optional **M/U privilege** and an **8-region PMP** (with Smepmp) in the `SECURE`
  configuration; user-trap delegation is a further option, off by default.
- Hardware **debug triggers** (breakpoints / watchpoints).
- Hardware **misaligned** load/store support.
- **RISC-V External Debug** (JTAG DTM + Debug Module).
- **Standalone modules**, each with its own test bench: an AXI4-Lite master bridge and a
  SECDED-ECC register file.
- A **FreeRTOS** demo with preemptive tasks, run in simulation.
- A **regression**: co-simulation of the smoke program, RVFI trace check, debug,
  trigger, interrupt, privilege, AXI and ECC self-checks.

## Where to start

- New here? Read [Getting Started](getting-started.md) to build and run the
  self-checking tests.
- Want the microarchitecture? See [Architecture](architecture.md) and
  [Branch Prediction](branch-prediction.md).
- Integrating it into an SoC? See [Memory Map](memory-map.md),
  [Bus Integration](bus-integration.md), and [Debug](debug.md).

## License

5-SIPP-ESR is released under the [MIT License](https://opensource.org/licenses/MIT).
