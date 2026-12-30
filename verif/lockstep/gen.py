#!/usr/bin/env python3
"""gen.py <seed> <instructions> <0|1 SECURE> > prog.S

Random program generator for the Spike lockstep. It complements riscv-dv's Python
generator, whose load/store and atomic streams do not all solve without a commercial
simulator. It favours what breaks pipelines: results used at every distance, misaligned
and overlapping memory accesses, atomics next to loads and stores, compressed and 32-bit
instructions mixed at both alignments, taken and not-taken branches, loops, calls,
indirect jumps, and synchronous traps. With SECURE=1 the body also runs in user mode under
random PMP rules, and faulting accesses are resumed by the trap handler.
"""
import random, sys
seed, count, secure = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3] == "1"
R = random.Random(seed); out = []; lab = 0
W = [r for r in range(5, 32) if r not in (8, 9, 26, 27)] + [10, 11, 12, 13, 14, 15] * 3   # x8 x9 data, x26 x27 reserved
rd = lambda: f"x{R.choice(W)}"
rs = lambda: f"x{R.choice(W)}" if R.random() < .93 else "x0"
cr = lambda: f"x{R.choice([10, 11, 12, 13, 14, 15])}"
base = lambda: R.choice(["x8", "x8", "x9"])
off = lambda: R.randrange(-40, 41)
e = lambda s: out.append("  " + s)
def label():
    global lab; lab += 1; return f"L{lab}"
R3 = "add sub sll slt sltu xor srl sra or and mul mulh mulhsu mulhu div divu rem remu andn orn xnor min minu max maxu rol ror sh1add sh2add sh3add bset bclr binv bext clmul clmulh clmulr czero.eqz czero.nez".split()
R1 = "clz ctz cpop sext.b sext.h zext.h orc.b rev8".split()
AMO = "amoswap amoadd amoxor amoand amoor amomin amomax amominu amomaxu".split()
def alu():
    k = R.random()
    if k < .5: e(f"{R.choice(R3)} {rd()},{rs()},{rs()}")
    elif k < .6: e(f"{R.choice(R1)} {rd()},{rs()}")
    elif k < .75: e(f"{R.choice('addi slti sltiu xori ori andi'.split())} {rd()},{rs()},{R.randrange(-2048, 2048)}")
    elif k < .85: e(f"{R.choice('slli srli srai rori bseti bclri binvi bexti'.split())} {rd()},{rs()},{R.randrange(32)}")
    elif k < .92: e(f"lui {rd()},{R.randrange(1 << 20)}")
    else: e(f"auipc {rd()},{R.randrange(1 << 20)}")
def comp():
    k = R.randrange(9); a, b = cr(), cr()
    e([f"c.addi {a},{R.choice([-32, -7, 1, 5, 31])}", f"c.li {a},{R.randrange(-32, 32)}", f"c.mv {a},{b}", f"c.add {a},{b}",
       f"c.{R.choice(['sub', 'xor', 'or', 'and'])} {a},{b}", f"c.{R.choice(['srli', 'srai', 'slli'])} {a},{R.randrange(1, 32)}",
       f"c.lw {a},{4 * R.randrange(8)}(x8)", f"c.sw {a},{4 * R.randrange(8)}(x8)",
       R.choice([f"c.lbu {a},{R.randrange(4)}(x8)", f"c.lh {a},{2 * R.randrange(2)}(x8)", f"c.sb {a},{R.randrange(4)}(x8)", f"c.sh {a},{2 * R.randrange(2)}(x8)",
                 f"c.mul {a},{b}", f"c.not {a}", f"c.zext.b {a}", f"c.sext.h {a}"])][k])
def mem():
    if R.random() < .55: e(f"{R.choice(['lb', 'lbu', 'lh', 'lhu', 'lw', 'lw'])} {rd()},{off()}({base()})")
    else: e(f"{R.choice(['sb', 'sh', 'sw', 'sw'])} {rs()},{off()}({base()})")
def amo():
    if R.random() < .7: e(f"{R.choice(AMO)}.w {rd()},{rs()},(x8)")
    else:
        e(f"lr.w {rd()},(x8)")
        if R.random() < .3: alu()
        e(f"sc.w {rd()},{rs()},(x8)")
def simple(): R.choices([alu, comp, mem, amo], [45, 25, 25, 5])[0]()
def branch():
    l = label(); e(f"{R.choice('beq bne blt bge bltu bgeu'.split())} {rs()},{rs()},{l}")
    for _ in range(R.randrange(6)): simple()
    out.append(f"{l}:")
def cbranch():
    l = label(); e(f"c.{R.choice(['beqz', 'bnez'])} {cr()},{l}")
    for _ in range(R.randrange(4)): simple()
    out.append(f"{l}:")
def loop():
    l = label(); e(f"li x27,{R.randrange(1, 9)}"); out.append(f"{l}:")
    for _ in range(R.randrange(1, 8)): R.choices([simple, branch], [9, 1])[0]()
    e("addi x27,x27,-1"); e(f"bnez x27,{l}")
def call():
    f, a = label(), label(); e(f"jal ra,{f}"); e(f"j {a}"); out.append(f"{f}:")
    for _ in range(R.randrange(5)): simple()
    e("ret"); out.append(f"{a}:")
def indirect():
    l = label(); e(f"la x26,{l}")
    for _ in range(R.randrange(3)): simple()
    e(R.choice(["jr x26", "jalr x1,0(x26)"])); alu(); out.append(f"{l}:")
def csr():
    e(R.choice([f"csrrw {rd()},mscratch,{rs()}", f"csrrs {rd()},mscratch,{rs()}", f"csrrc {rd()},mscratch,{rs()}", f"csrrwi {rd()},mscratch,{R.randrange(32)}",
                f"csrr {rd()},mcause", f"csrr {rd()},mepc", f"csrr {rd()},mtval", f"csrr {rd()},mstatus", f"csrr {rd()},misa", f"csrr {rd()},mtvec", f"csrr {rd()},minstret"]))
def trap():
    e(R.choice(["ebreak", "c.ebreak", ".word 0xffffffff", ".word 0x0000000b", "csrr x5,0x015", "csrw mhartid,x5", f"{R.choice(AMO)}.w {rd()},{rs()},(x9)",
                "lr.w x5,(x9)", "fence", "fence.i", "wfi", undef(), undef()]))
def undef():                    # undefined codes next to ECALL, EBREAK, MRET, WFI (rd or rs1 not zero), the CSR instructions and the fences
    k = R.randrange(6); x = R.choice([0, R.randrange(32)]); d = R.choice(W)
    if k < 4: f = R.choice([1 << R.randrange(10), R.randrange(1, 1024)]); v = R.choice([0x73, 0x100073, 0x30200073, 0x10500073]) | (f & 31) << 7 | (f >> 5) << 15
    elif k == 4: v = R.choice([0x300, 0x340, 0x341, 0x342, 0xF14]) << 20 | x << 15 | 4 << 12 | d << 7 | 0x73
    else: v = R.choice([0, R.getrandbits(12)]) << 20 | x << 15 | R.randrange(2, 8) << 12 | R.choice([0, d]) << 7 | 0x0F
    return f".word 0x{v:08x}"
def body(n):
    s = len(out)
    while len(out) - s < n: R.choices([simple, branch, cbranch, loop, call, indirect, csr, trap], [70, 9, 6, 3, 4, 2, 3, 2])[0]()
print(""".globl _start
.section .text
_start:
  la t0, handler
  csrw mtvec, t0
  la sp, stack_top
  la x8, data+128
  la x9, data+193""")
for r in range(1, 32):
    if r not in (2, 8, 9): print(f"  li x{r},{R.choice([0, 1, -1, 0x80000000, 0x7fffffff, R.getrandbits(32), R.getrandbits(32), R.getrandbits(32)])}")
body(count)
if secure:
    e("j pmpset"); out.append(".align 2\npmpset:")
    # entry 0/1: a few words of the data area with random rights; 2: all of RAM
    lo = 4 * R.randrange(20, 40); hi = lo + 4 * R.randrange(1, 8)
    for i, a in enumerate((lo, hi)): e(f"la x5,data+{a}"); e("srli x5,x5,2"); e(f"csrw pmpaddr{i},x5")
    e("li x5,-1"); e("csrw pmpaddr2,x5")
    e(f"li x5,{0x1f0000 | (0x08 | R.choice([0, 1, 3, 4, 5, 7])) << 8 | R.choice([0, 0x10 | R.choice([0, 1, 3])])}"); e("csrw pmpcfg0,x5")
    e("li x5,0x1800"); e("csrc mstatus,x5"); e("la x5,user"); e("csrw mepc,x5"); e(f"li x5,{R.getrandbits(32)}"); e("mret"); out.append("user:")
    body(count)
    e("li a7,93"); e("ecall")
print("\n".join(out))
print("""  j finish
.align 2
handler:                      # resume after the faulting instruction; a7=93 ecall ends
  addi sp, sp, -16
  sw t0, 0(sp)
  sw t1, 4(sp)
  csrr t0, mcause
  li t1, 8
  bne t0, t1, 1f
  li t1, 93
  beq a7, t1, finish
1:csrr t1, mepc
  lbu t0, 0(t1)
  andi t0, t0, 3
  addi t1, t1, 2
  addi t0, t0, -3
  bnez t0, 2f
  addi t1, t1, 2
2:csrw mepc, t1
  lw t0, 0(sp)
  lw t1, 4(sp)
  addi sp, sp, 16
  mret
finish:
  la t0, tohost
  li t1, 1
  sw t1, 0(t0)
3:j 3b
.section .tohost,"aw",@progbits
.align 6
.globl tohost
tohost: .dword 0
.align 6
.globl fromhost
fromhost: .dword 0
.data
.align 8
data:""")
for _ in range(96): print(f"  .word {R.getrandbits(32)}")
print(".align 4\nstack: .space 256\nstack_top:")
