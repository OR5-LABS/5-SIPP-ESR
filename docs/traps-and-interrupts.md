# Traps & Interrupts

5-SIPP-ESR implements **precise** traps: when an instruction faults, no later
instruction has changed architectural state, and the trapping instruction's PC
is recorded in `mepc` (or `uepc` for a delegated user trap).

## Synchronous exceptions

| Cause | Condition |
|-------|-----------|
| 1 | instruction access / PMP fault (`SECURE`) |
| 2 | illegal instruction: every code outside the implemented extensions, an access to an unknown CSR or to one above the current privilege |
| 3 | breakpoint (`EBREAK`, or a hardware trigger) |
| 4 | misaligned `LR.W` |
| 5 | load access / PMP fault |
| 6 | misaligned `SC.W` or `AMO*.W` |
| 7 | store/AMO access / PMP fault |
| 8 | environment call from User mode (`SECURE`) |
| 11 | environment call from Machine mode |

Misaligned loads and stores complete in hardware. Access faults are raised by the PMP.

## Interrupts

The core accepts the standard machine interrupt lines, gated by `mie` and, in
Machine mode, by `mstatus.MIE`; in User mode they are always enabled:

- **Machine timer** (`MTIP`) — driven by the CLINT `mtime` / `mtimecmp`.
- **Machine software** (`MSIP`) — the CLINT software-interrupt register.
- **Machine external** (`MEIP`) — the `irq_ext` input of the core.

On an accepted trap the core saves the PC to `mepc`, records the cause in
`mcause` (and the faulting value in `mtval`), updates `mstatus`, and jumps to
the `mtvec` base, or in vectored mode to base + 4 × cause for an interrupt. `MRET` restores the pre-trap state and resumes.

## Delegation to User mode (`N`)

With `SECURE = 1` and `USER_TRAPS = 1` (off by default), selected exceptions can be
delegated to User mode via `medeleg`. A delegated trap vectors to `utvec`, saves
`uepc` / `ucause` / `utval`, keeps the core in User mode, and returns with
`URET`. This lets a user-level runtime handle its own traps without entering
Machine mode. Interrupts are handled in Machine mode.
