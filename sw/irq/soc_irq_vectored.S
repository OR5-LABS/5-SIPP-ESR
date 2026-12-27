# Vectored mode: an interrupt that is pending while mtvec is written, or that is enabled right
# after that write, enters the new table at BASE + 4 * cause.
    .include "common.inc"
    .section .text.init, "ax"
    .globl _start
_start:
    li   t1, 0x02004000
    sw   x0, 0(t1)                  # mtimecmp = 0: the timer line stays high
    sw   x0, 4(t1)
    li   t0, 0x80
    csrw mie, t0
    la   s0, table1 + 1
    la   s1, table2 + 1
    li   s2, 0                      # entries through table 1
    li   s3, 0                      # entries through table 2
    li   s4, 0
    # 1: mtvec, then the enabling write
    csrw mtvec, s0
    csrsi mstatus, 8
    addi s4, s4, 1                  # must not run: the handler skips it
    csrci mstatus, 8
    # 2: a new table directly before the enabling write
    csrw mtvec, s1
    csrsi mstatus, 8
    addi s4, s4, 1
    csrci mstatus, 8
    # 3: MPIE set, table changed directly before MRET
    la   t0, 3f
    csrw mepc, t0
    li   t0, 0x1880
    csrw mstatus, t0
    csrw mtvec, s0
    mret
3:  addi s4, s4, 1
    csrci mstatus, 8
    li   a0, 2
    li   t0, 2
    bne  s2, t0, 1f
    li   a0, 3
    li   t0, 1
    bne  s3, t0, 1f
    li   a0, 4
    bnez s4, 1f
    li   a0, 1
1:  PASS_FAIL
    .option norvc
    .align 8
table1:
    .rept 7
    j    wrong
    .endr
    j    h1
    .align 8
table2:
    .rept 7
    j    wrong
    .endr
    j    h2
wrong:
    li   a0, 5
    PASS_FAIL
h1: addi s2, s2, 1
    j    back
h2: addi s3, s3, 1
back:                               # skip the dropped "addi" (2 bytes) with MIE = 0
    csrr t0, mepc
    lhu  t1, 0(t0)
    andi t1, t1, 3
    addi t0, t0, 2
    li   t2, 3
    bne  t1, t2, 4f
    addi t0, t0, 2
4:  csrw mepc, t0
    li   t0, 0x80
    csrc mstatus, t0
    mret
