# Compressed HINT encodings must execute as no-ops (unprivileged spec, "HINT instructions").
# Exit code = number of traps taken; 0 passes. Run with verif/tb: vtop hint.elf
.globl _start
.section .text.init
_start: la t0, h
 csrw mtvec, t0
 .option rvc
 li s0, 0
 .hword 0x0002   # c.slli x0,0  HINT
 .hword 0x007e   # c.slli x0,31 HINT
 .hword 0x0282   # c.slli x5,0  HINT
 .hword 0x8401   # c.srli s0,0 HINT
 .hword 0x6005   # c.lui x0,1   HINT
 .hword 0x4005   # c.li x0,1    HINT
 .hword 0x8016   # c.mv x0,x5   HINT
 .hword 0x9016   # c.add x0,x5  HINT
 .hword 0x0005   # c.nop 1      HINT
 .hword 0x0081   # c.addi x1,0  HINT
 .align 2
 li t0, 0xc0000008
 sw s0, 0(t0)
1: j 1b
 .align 2
h: addi s0,s0,1
 csrr t1, mepc
 addi t1,t1,2
 csrw mepc,t1
 mret
