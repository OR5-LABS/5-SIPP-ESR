# Debug

5-SIPP-ESR implements **RISC-V External Debug** (specification 0.13): a JTAG Transport Module (DTM) plus
a Debug Module (DM) that let an external debugger halt the core and inspect or
modify its state. Hardware triggers add self-hosted breakpoints and watchpoints.

## Debug Module

- **Halt / resume** — request a halt at an instruction boundary; the core enters
  debug mode, saves the PC to `dpc`, sets `dcsr.cause`, and parks. `resume`
  restores `dpc` and continues.
- **Single-step** — execute one instruction and re-enter debug. Interrupts are held
  off while stepping.
- **Register & memory access** — read and write any GPR (and CSRs) through the
  abstract command interface while halted, plus 32-bit system-bus memory access,
  single and in blocks.
- **`ebreak`** — with `dcsr.ebreakm` set, `ebreak` enters debug mode instead of
  trapping (in User mode too).

`build.sh debug` runs a self-check over JTAG that halts the core, reads registers, `misa`
and `dpc`, writes and reads back a register and a memory word, resumes, checks that the
program continues, and single-steps one instruction.

## Hardware triggers

5-SIPP-ESR has two `mcontrol6` triggers (`rtl/five_sipp_esr_trigger.sv`). They compare the
PC or the data address with `tdata2` for equality. `tdata1` and `tdata2` are written by
Machine-mode software or by the debugger:

- **Execute (PC-match) breakpoint** — fire when the PC matches `tdata2`.
- **Load/store (address-match) watchpoint** — fire when a data access matches.

A trigger raises a breakpoint exception (cause 3, `mtval` = the matched PC or
address) or enters debug mode. Triggers are programmed through `tselect` /
`tdata1` / `tdata2` and enumerated via `tinfo`. `build.sh trigger` covers an execute
and a store trigger, each with a near-miss negative control.

The `m` and `u` bits choose the privilege modes in which a trigger fires. LR counts
as a load, SC as a store, an AMO as both. The stopped instruction has no effect.
An execute breakpoint comes before every exception of the same instruction. A
load/store watchpoint comes after a fetch fault or an illegal instruction, and
before misaligned-address and access faults. `build.sh trigprio` tests this order
for both trigger actions.
