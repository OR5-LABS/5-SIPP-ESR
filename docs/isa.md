# Instruction Set

5-SIPP-ESR implements **RV32IMAC** plus the `B` bit-manipulation extension, `Zbc`, `Zicond`,
`Zcb`, `Zicsr` and `Zifencei`.

## Base and standard extensions

| Extension | Description |
|-----------|-------------|
| **RV32I** | base 32-bit integer instruction set |
| **M** | integer multiply / divide (`MUL`, `MULH*`, `DIV*`, `REM*`) |
| **A** | atomics — `LR.W` / `SC.W` and the nine `AMO<op>.W` operations |
| **C** | compressed 16-bit instructions |
| **Zcb** | additional compressed instructions |
| **Zicsr** | control-and-status register access |
| **Zifencei** | `FENCE.I` |
| **Zicond** | `CZERO.EQZ`, `CZERO.NEZ` |

## Bit-manipulation (`B` and `Zbc`)

The `B` extension consists of `Zba`, `Zbb` and `Zbs`. `Zbc` is a separate extension:

| Sub-extension | Instructions |
|---------------|--------------|
| **Zba** | address generation — `SH1ADD`, `SH2ADD`, `SH3ADD` |
| **Zbb** | basic bit-manip — `ANDN`, `ORN`, `XNOR`, `CLZ`, `CTZ`, `CPOP`, `MIN[U]`, `MAX[U]`, `SEXT.B/H`, `ZEXT.H`, `ROL`, `ROR[I]`, `ORC.B`, `REV8` |
| **Zbc** | carry-less multiply — `CLMUL`, `CLMULH`, `CLMULR` |
| **Zbs** | single-bit — `BCLR`, `BEXT`, `BINV`, `BSET` (+ immediates) |

## Atomics (`A`)

`LR.W` sets a word reservation; `SC.W` succeeds only if the reservation is still
valid; the nine `AMO<op>.W` variants
(`swap`, `add`, `and`, `or`, `xor`, `min`, `max`, `minu`, `maxu`) perform a
read-modify-write to a naturally-aligned word. A misaligned address raises an
address-misaligned exception (cause 4 for `LR.W`, 6 for the others). The reservation is
also lost by any store of the hart.

## Misaligned access

Misaligned loads and stores are handled **in hardware** rather than trapping. An access
that crosses a word boundary takes two memory beats.

## Privileged ISA

Machine mode is always present. The `SECURE` configuration adds User mode;
user-level traps (the `N` draft) need `USER_TRAPS` as well. See
[Privilege & Security](privilege-and-security.md) and [CSRs](csrs.md).

## Tests

The instructions are tested with `riscv-arch-test`, `riscv-tests` and random programs
compared with Spike — see [Verification](verification.md).
