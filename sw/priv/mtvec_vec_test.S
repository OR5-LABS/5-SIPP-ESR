# mtvec.MODE=1 (vectored): exceptions go to BASE, machine timer/software interrupts to BASE+4*cause.
    .section .text
    .globl _start
_start:
    la   t0, vtab
    ori  t0, t0, 1
    csrw mtvec, t0
    ecall                           # exception -> BASE
    li   a0, 2
    j    done
    .align 6
vtab:
    j    ok
    .rept 15
    j    bad
    .endr
ok: li   a0, 1
    j    done
bad: li  a0, 2
done:
    li   t0, 0x20000000
    sw   a0, 0(t0)
2:  j    2b
