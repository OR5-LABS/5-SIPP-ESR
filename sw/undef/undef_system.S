# Codes next to ECALL, EBREAK, MRET, WFI, the CSR instructions and the fences that are not defined: each is an
# illegal instruction with the code in mtval and has no effect. Then the defined ones, which must still work.
#   ECALL, EBREAK, MRET, WFI with one bit of rd or rs1 set, or all of them
#   SYSTEM with funct3 = 4, with the address of a CSR that exists
#   MISC-MEM with funct3 = 2 to 7 (0 is FENCE, 1 is FENCE.I)
# Machine mode; -DU: the codes run in user mode (SECURE core); -DU -DTW: also with mstatus.TW = 1.
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    la   t0, handler
    csrw mtvec, t0
    li   s0, 0                      # traps
    li   s3, 0                      # codes run
    li   s5, 2                      # expected cause
    li   ra, 0x1234
    li   t0, 0x5678
    csrw mscratch, t0
#ifdef U
    li   t0, -1
    csrw pmpaddr0, t0
    li   t0, 0x1F
    csrw pmpcfg0, t0                # user mode may access everything
#ifdef TW
    li   t0, 1 << 21
    csrw mstatus, t0
#else
    csrw mstatus, x0
#endif
    la   t0, codes
    csrw mepc, t0
    mret
    .align 2
codes:
#endif
    .macro RUN code                 # one trap, and x1 as before
#ifndef U
    la   t0, fail
    csrw mepc, t0                   # where an executed MRET would go
#endif
    li   s1, \code
    li   s2, 0
    .word \code
    li   t0, 1
    bne  s2, t0, fail
    li   t0, 0x1234
    bne  ra, t0, fail
    addi s3, s3, 1
    .endm
    .irp base, 0x00000073, 0x00100073, 0x30200073, 0x10500073
    .irp field, 1<<7, 1<<8, 1<<9, 1<<10, 1<<11, 1<<15, 1<<16, 1<<17, 1<<18, 1<<19, 0xF8F80
    RUN  (\base|\field)
    .endr
    .endr
    .irp code, 0x300040F3, 0x3000C0F3, 0x340040F3, 0x3400C0F3, 0x30004073, 0xF14040F3
    RUN  \code
    .endr
    .irp f3, 2, 3, 4, 5, 6, 7
    RUN  (0x0000000F|(\f3<<12))
    RUN  (0x0010808F|(\f3<<12))
    .endr
    li   t0, 62
    bne  s3, t0, fail
    bne  s0, t0, fail
    # defined: fences with any rd and rs1 (to be ignored), WFI, ECALL, EBREAK
    .word 0x0FF0808F                # FENCE
    .word 0x0000908F                # FENCE.I
#ifndef TW
    wfi
#endif
    bne  s0, t0, fail
    li   t1, 0x1234
    bne  ra, t1, fail
#ifdef TW
    li   s1, 0x10500073
    wfi                             # user mode, TW = 1: illegal instruction
#endif
#ifdef U
    li   s5, 8
#else
    li   s5, 11
#endif
    li   s1, 0
    ecall
    li   s5, 3
    la   s1, 1f
1:  ebreak
#ifdef TW
    li   t0, 65
#else
    li   t0, 64
#endif
    bne  s0, t0, fail
#ifndef U
    csrr t0, mscratch
    li   t1, 0x5678
    bne  t0, t1, fail
#endif
    li   a0, 1
    j    done
fail:
    li   a0, 2
done:
    li   t6, 0x20000000             # tohost
    sw   a0, 0(t6)
1:  j    1b
    .align 4
handler:
    csrr t5, mcause
    bne  t5, s5, fail
    csrr t5, mtval
    bne  t5, s1, fail
    addi s0, s0, 1
    addi s2, s2, 1
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    mret
