# Architecture

5-SIPP-ESR is a **5-stage, in-order, single-issue** pipeline — the classic
fetch / decode / execute / memory / writeback arrangement. One instruction is
fetched, executed, and retired per cycle in the common case; divides,
accesses that cross a word boundary and atomic read-modify-writes take more
cycles and stall the pipeline.

## Pipeline

```
   IF            ID              EX               MEM            WB
+--------+   +----------+   +-------------+   +-----------+   +-----------+
| fetch  |   | decode + |   | ALU / B /   |   | load data |   | register  |
| +      |   | regfile  |   | branch /div |   | multiply  |   | write,    |
| predict|-->| read     |-->| CSR / traps |-->| sum, 2nd  |-->| retire    |
| (BTB/  |   |          |   | PMP, load/  |   | beat, AMO |   |           |
|  gshare|<--+----------+---+ store addr. |   |           |   |           |
+--------+   redirect / flush              +--- forward ---+
```

- **IF — instruction fetch + predict.** Fetches the next instruction (32-bit or
  a 16-bit compressed form expanded by the RVC decoder) and consults the branch
  predictor for the next PC.
- **ID — decode + operand fetch.** Decodes the instruction and reads the
  register file. A jump, return or predicted-taken branch that the BTB did not
  know redirects the fetch from here.
- **EX — execute.** Performs the ALU / bit-manipulation / branch operation over
  operands resolved through the forwarding network, runs divides, accesses the
  CSRs, checks the PMP (`SECURE`), issues the address of a load or store, and
  takes all traps and interrupts.
- **MEM — memory access.** Receives the load data, sums the partial products of a
  multiply, evaluates bit counts, min/max and carry-less multiplies, and drives the
  further beats of atomics and of accesses that cross a word boundary.
- **WB — writeback.** Writes the result to the register file and reports the
  retired instruction.

## Hazard handling

Hazards are handled by these mechanisms:

- **Forwarding network:** results are bypassed from the EX/MEM and MEM/WB
  registers to the execute stage, so back-to-back dependent ALU instructions do
  not stall.
- **Load-use interlock:** a single-cycle stall when an instruction consumes the
  result of an immediately preceding load, atomic, multiply, bit count, min/max or
  carry-less multiply (all ready in MEM).
- **Multi-cycle freeze:** a divide, a two-beat misaligned access and an atomic
  read-modify-write hold the pipeline until they complete.
- **Redirect / flush:** a branch misprediction (or a trap) flushes the wrongly
  fetched instructions and redirects the front end (three bubbles).

## Datapath leaf cells

The reusable datapath blocks live in
[`rtl/common/`](https://github.com/OR5-LABS/5-SIPP-ESR/tree/main/rtl/common): the
ALU, the bit-manipulation unit for the MEM stage, the divider, the register
file `five_sipp_esr_regfile.sv`, the CSR file, the immediate generator, the
branch comparator, the instruction decoder, the RVC expander, and the PMP
checker. The core, SoC, UART, AXI4-Lite bridge, trigger unit and Debug
Module (`five_sipp_esr_debug.sv`) live in `rtl/`; the multiplier and the halt, resume and
step control are in `five_sipp_esr_core.sv`. The AXI4-Lite bridge and the SECDED register file
`five_sipp_esr_regfile_ecc.sv` are standalone modules, each with its own test bench.

See [Branch Prediction](branch-prediction.md) for the predictor, and
[Instruction Set](isa.md) for the supported ISA.
