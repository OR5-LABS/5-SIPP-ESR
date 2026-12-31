# Control & Status Registers

5-SIPP-ESR implements the machine-mode CSRs required for trap handling, timers, and
identification, plus the protection CSRs in the `SECURE` configuration and the
user-trap (`N`) CSRs if `USER_TRAPS` is set as well.

## Machine-mode CSRs

| CSR | Purpose |
|-----|---------|
| `misa` | ISA identification, read-only (RV32 + I/M/A/C + B; U when `SECURE`) |
| `mstatus` | global interrupt-enable, previous privilege (`MPP`); with `SECURE` also `MPRV` and `TW` |
| `mstatush` | reads 0 |
| `mtvec` | machine trap-vector base; direct or vectored mode |
| `mepc` | machine exception PC |
| `mcause` | machine trap cause |
| `mtval` | machine trap value (faulting address / instruction) |
| `mie` / `mip` | interrupt-enable / interrupt-pending |
| `mscratch` | scratch register for trap handlers |
| `mcycle(h)` / `minstret(h)` | 64-bit cycle and retired-instruction counters |
| `mhpmcounter3..6(h)` / `mhpmevent3..6` | programmable event counters: cycles, retired instructions, branches, taken branches, loads, stores |
| `mhpmcounter7..31(h)` / `mhpmevent7..31` | read 0 |
| `mvendorid` / `marchid` / `mimpid` / `mhartid` / `mconfigptr` | identification |

The counters are machine-level CSRs. With `SECURE`, `mcounteren` and `menvcfg(h)` read 0.

## User-trap (`N`) CSRs — `SECURE = 1` and `USER_TRAPS = 1`

This option is off by default and follows the `N` draft. When it is on, the
user-level trap CSRs are provided: `ustatus`, `uie`, `uip`, `utvec`, `uepc`, `ucause`, `utval`,
`uscratch`, together with `medeleg` for delegating exceptions to User
mode and the `URET` instruction. Interrupts go to Machine
mode; `uie` / `uip` read back what was written. See
[Privilege & Security](privilege-and-security.md).

## Protection CSRs — `SECURE`

The 8-region PMP is configured through the standard `pmpcfg0..3` and
`pmpaddr0..15` CSRs, with `mseccfg` for the Smepmp (enhanced PMP) rules. Entries
0 to 7 hold the rules; the CSRs of entries 8 to 15 read 0 and ignore writes.

## Debug-trigger CSRs

Hardware triggers use `tselect`, `tdata1` (`mcontrol6`), `tdata2`, and `tinfo`.
See [Debug](debug.md).

## Access rules

An access to a machine-mode CSR from User mode, a write to a read-only CSR, or an
access to any other CSR address raises an illegal-instruction exception.
