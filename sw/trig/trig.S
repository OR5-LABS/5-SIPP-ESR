// Hardware triggers against everything else that can happen to the same instruction (SECURE core).
//   -DACT=0|1    trigger action: breakpoint exception, or Debug Mode
//   -DC_<case>   the case: x_* execute trigger, l_* load/store trigger, *_u in U-mode, n_* controls
// The instruction at "target" is reached by MRET with the trigger armed. Expected values are in
//   s0 cause   s1 mepc/dpc   s2 mtval   s3 mscratch   s4 privilege mode of target   s5 ACT
//   s6/s7 interrupts taken before it / expected.  a5 and the word at 0x80000100 must not change.
// With ACT=1 the test bench checks the same registers when the core enters Debug Mode.
#define M 3
#define U 0
#define EXEC 0x4
#define LDST 0x3
#define ADDR 0x80000100
#define DENY_TARGET 1
#define DENY_DATA 2
#ifndef ACT
#define ACT 0
#endif
// defaults: execute trigger in M-mode, breakpoint expected
#define MODE M
#define KIND EXEC
#define EXP 3
#define DENY 0
#define IRQ 0
#define OFFS 0
#define INSN nop
#define TBITS (0x08 + (MODE / 3) * 0x38)     // u bit, or m bit in M-mode

#if   defined C_n_x_nop            // controls: these pass with either priority
#elif defined C_x_ecall
#undef INSN
#define INSN ecall
#elif defined C_x_ebreak
#undef INSN
#define INSN ebreak
#elif defined C_x_illegal
#undef INSN
#define INSN .word 0xffffffff
#elif defined C_x_fetch_denied
#undef DENY
#define DENY DENY_TARGET
#elif defined C_x_load_denied
#undef INSN
#define INSN lw a5, 0(a6)
#undef DENY
#define DENY DENY_DATA
#elif defined C_x_store_denied
#undef INSN
#define INSN sw a5, 0(a6)
#undef DENY
#define DENY DENY_DATA
#elif defined C_x_amo_misaligned
#undef INSN
#define INSN amoadd.w a5, a5, (a6)
#undef OFFS
#define OFFS 2
#elif defined C_x_csrw             // no CSR write by the instruction that the trigger stops
#undef INSN
#define INSN csrrwi a5, mscratch, 5
#elif defined C_x_mret             // no return either
#undef INSN
#define INSN mret
#elif defined C_f_mret_denied      // MRET in a word that must not be fetched: no return, cause 1
#undef INSN
#define INSN mret
#undef DENY
#define DENY DENY_TARGET
#undef TBITS
#define TBITS 0
#undef EXP
#define EXP 1
#elif defined C_x_ecall_irq        // a pending interrupt is taken first, then the trigger fires
#undef INSN
#define INSN ecall
#undef IRQ
#define IRQ 1
#elif defined C_x_ecall_u
#undef INSN
#define INSN ecall
#undef MODE
#define MODE U
#elif defined C_x_illegal_u        // an M-mode CSR
#undef INSN
#define INSN csrr a5, mscratch
#undef MODE
#define MODE U
#elif defined C_x_fetch_denied_u
#undef DENY
#define DENY DENY_TARGET
#undef MODE
#define MODE U
#elif defined C_n_l_load
#undef INSN
#define INSN lw a5, 0(a6)
#undef KIND
#define KIND LDST
#elif defined C_n_l_store
#undef INSN
#define INSN sw a5, 0(a6)
#undef KIND
#define KIND LDST
#elif defined C_n_l_illegal        // LD does not exist on RV32: illegal instruction comes first
#undef INSN
#define INSN .word 0x00083783
#undef KIND
#define KIND LDST
#undef EXP
#define EXP 2
#elif defined C_l_load_denied
#undef INSN
#define INSN lw a5, 0(a6)
#undef KIND
#define KIND LDST
#undef DENY
#define DENY DENY_DATA
#elif defined C_l_store_denied
#undef INSN
#define INSN sw a5, 0(a6)
#undef KIND
#define KIND LDST
#undef DENY
#define DENY DENY_DATA
#elif defined C_l_lr
#undef INSN
#define INSN lr.w a5, (a6)
#undef KIND
#define KIND 1
#elif defined C_l_sc
#undef INSN
#define INSN sc.w a5, a5, (a6)
#undef KIND
#define KIND 2
#elif defined C_l_amo_load
#undef INSN
#define INSN amoadd.w a5, a5, (a6)
#undef KIND
#define KIND 1
#elif defined C_l_amo_store
#undef INSN
#define INSN amoadd.w a5, a5, (a6)
#undef KIND
#define KIND 2
#elif defined C_l_amo_misaligned
#undef INSN
#define INSN amoadd.w a5, a5, (a6)
#undef KIND
#define KIND LDST
#undef OFFS
#define OFFS 2
#elif defined C_l_load_denied_u
#undef INSN
#define INSN lw a5, 0(a6)
#undef KIND
#define KIND LDST
#undef DENY
#define DENY DENY_DATA
#undef MODE
#define MODE U
#elif defined C_x_nop_u            // the u bit arms a trigger for U-mode ...
#undef MODE
#define MODE U
#elif defined C_x_mbit_in_u        // ... and the m bit alone does not (EXP 0: no trap)
#undef MODE
#define MODE U
#undef TBITS
#define TBITS 0x40
#undef EXP
#define EXP 0
#elif defined C_n_ubit_in_m        // the u bit alone does nothing in M-mode
#undef TBITS
#define TBITS 0x08
#undef EXP
#define EXP 0
#else
#error unknown case
#endif

    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, -1
    csrw pmpaddr1, t0
    li   t0, 0x1F00                 // entry 1: everything allowed
    csrw pmpcfg0, t0
    li   a6, ADDR + OFFS
    li   t0, ADDR
    li   t1, 0x55
    sw   t1, 0(t0)
    li   t1, 7
    csrw mscratch, t1
    li   a5, 0x1234
    li   s0, EXP
    la   s1, target
#if EXP == 2
    li   s2, 0x00083783
#elif EXP == 1
    mv   s2, s1
#elif EXP != 3
    li   s2, 0
#elif KIND == EXEC
    mv   s2, s1
#else
    mv   s2, a6
#endif
    li   s3, 7
    li   s4, MODE
    li   s5, ACT
#if EXP != 3
    li   s5, 0                      // the trigger does not fire: a normal trap
#endif
    li   s6, 0
    li   s7, IRQ
#if KIND == EXEC
    csrw tdata2, s1
#else
    csrw tdata2, a6
#endif
    li   t0, 0x60000000 | (ACT << 12) | TBITS | KIND
    csrw tdata1, t0
#if DENY
#if DENY == DENY_TARGET
    srli t0, s1, 2
#else
    li   t0, ADDR >> 2
#endif
    csrw pmpaddr0, t0
    li   t0, 0x1F90                 // entry 0: one word, locked, no access in any mode
    csrw pmpcfg0, t0
#endif
#if IRQ
    li   t0, 0x80
    csrw mie, t0
    li   t0, 0x02004000             // the test bench raises the timer line
    sw   x0, 0(t0)
#endif
    csrw mepc, s1
    li   t0, (MODE << 11) | (IRQ << 7)
    csrw mstatus, t0
    mret
    .align 2
target:
    INSN
#if EXP == 0
    li   a0, 1
#else
    li   a0, 99                     // no trap at all
#endif
    j    done

    .align 2
handler:
    csrr t0, mcause
    bgez t0, 1f
    addi s6, s6, 1                  // interrupt: in front of target, once
    csrr t1, mepc
    li   a0, 20
    bne  t1, s1, done
    li   t0, 0x02004000
    li   t1, 1
    sw   t1, 0(t0)
    mret
1:  li   a0, 98
    bnez s5, done                   // Debug Mode expected
    li   a0, 21
    bne  t0, s0, done
    csrr t0, mepc
    li   a0, 22
    bne  t0, s1, done
    csrr t0, mtval
    li   a0, 23
    bne  t0, s2, done
    csrr t0, mscratch
    li   a0, 24
    bne  t0, s3, done
    csrr t0, mstatus
    srli t0, t0, 11
    andi t0, t0, 3
    li   a0, 25
    bne  t0, s4, done
    li   t0, 0x1234
    li   a0, 26
    bne  a5, t0, done
    li   a0, 27
    bne  s6, s7, done
    // memory: read back with MPRV off; a locked PMP entry forbids the read, so those cases are
    // checked by the test bench (it reports a changed word as code 28)
    li   a0, 1
done:
    li   t0, 0x20000000
    sw   a0, 0(t0)
9:  j    9b
