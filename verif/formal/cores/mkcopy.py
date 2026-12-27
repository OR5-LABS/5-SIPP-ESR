#!/usr/bin/env python3
"""mkcopy.py <esr3|em3|en3|es3|es5> <repo root> <out dir>

Makes a verification copy of a core's RTL for riscv-formal. The RVFI port of these cores
reports compressed instructions in their expanded form, only the first word of an access and
no memory access for atomics; EM and EN also report wrong source values for an access that
crosses a word. 3-SIPP-ESR reports a source register for LUI, AUIPC and JAL.
They have no riscv-formal alternative arithmetic. The copy fills these gaps. 5-SIPP-ES and
3-SIPP-ES have no RVFI port: their copies only get the alternative arithmetic, and fcore_es5.sv
and fcore_es3.sv build the trace. Nothing under rtl/ is changed.

Everything that is added stands inside `ifdef RISCV_FORMAL. The script checks that: with the
define off, the preprocessed copy must equal the preprocessed original, or it stops.
"""
import os, re, shutil, subprocess, sys
core, root, out = sys.argv[1:4]
F, E, A = "`ifdef RISCV_FORMAL\n", "`endif\n", "`ifdef RISCV_FORMAL_ALTOPS\n"
files = {}
def load(rel): files.setdefault(rel, open(f"{root}/{rel}").read())
def sub(rel, old, new):
    load(rel); n = files[rel].count(old)
    if n != 1: sys.exit(f"{rel}: expected the text once, found it {n} times: {old[:70]!r}")
    files[rel] = files[rel].replace(old, new)
def rvfi_assigns(rel, d):
    """replace assignments inside the existing RISCV_FORMAL block"""
    for k, v in d.items():
        load(rel); s, n = re.subn(rf"assign {k}\s*=[^;]*;", f"assign {k} = {v};", files[rel])
        if n != 1: sys.exit(f"{rel}: {k}: {n} assignments"); 
        files[rel] = s

MUL = """  logic [31:0] alt_mul;
  always_ff @(posedge clk) if (!%s) unique case (funct3[1:0])
    2'b01  : alt_mul <= (op1 + op2) ^ 32'hf6583fb7;
    2'b10  : alt_mul <= (op1 - op2) ^ 32'hecfbe137;
    2'b11  : alt_mul <= (op1 + op2) ^ 32'h949ce5e8;
    default: alt_mul <= (op1 + op2) ^ 32'h5876063e;
  endcase
"""
DIV = """          result_q <= (a_q - alt_b) ^ (want_rem ? (alt_s ? 32'h8da68fa5 : 32'h3138d0e1) : (alt_s ? 32'h7f8529ec : 32'h10e8fd70));
          alt_n <= alt_b[1:0]; if (alt_b[1:0] == 2'd0) begin done_q <= 1'b1; state <= S_IDLE; end else state <= S_DIV;
"""
def altdiv(rel, start, sgn):
    """The divider keeps its handshake and replaces the iteration. The latency depends on the
    operands, as in the real unit: 0 to 3 cycles more than the shortest one (divisor bits 1:0;
    division by zero is among the shortest, as it really is)."""
    load(rel); s = files[rel]
    i = s.index("          if (div_by_zero || "); end = "          end else state <= S_DIV;\n"
    j = s.index(end, i) + len(end)
    s = s[:i] + A + DIV + "`else\n" + s[i:j] + E + s[j:]
    a = "        S_DIV: begin\n"; b = "        S_FIN: begin\n"; assert s.count(a) == 1 and s.count(b) == 1
    i = s.index(a) + len(a); j = s.index("        end\n\n" + b)
    s = s[:i] + A + "          alt_n <= alt_n - 2'd1; if (alt_n == 2'd1) begin done_q <= 1'b1; state <= S_IDLE; end\n`else\n" + s[i:j] + E + s[j:]
    assert s.count(start) == 1
    s = s.replace(start, start + "\n" + A + f"          alt_b <= b; alt_s <= {sgn};\n" + E)
    d = "  logic            done_q;\n"; i = s.index(d)
    files[rel] = s[:i] + A + "  logic [31:0] alt_b; logic alt_s; logic [1:0] alt_n;\n" + E + s[i:]

if core == "esr3":
    c, tree = "rtl/three_sipp_esr_core.sv", ["rtl"]
    sub(c, "        fx_instr       <= fetched_instr;\n", "        fx_instr       <= fetched_instr;\n" + F +
        "        fx_raw         <= is_comp_f ? {16'b0, pc[1] ? imem_rdata[31:16] : imem_rdata[15:0]} : fetched_instr;\n" + E)
    sub(c, "  logic            rvfi_intr_r;\n", "  logic            rvfi_intr_r;\n  logic [31:0]     xw_raw;\n")
    sub(c, "  logic [XLEN-1:2] faddr_n;\n", F + "  logic [31:0] fx_raw;             // instruction as fetched\n" + E + "  logic [XLEN-1:2] faddr_n;\n")
    # RVFI: an interrupt taken after an instruction does not change that instruction's next PC
    if "x_pc_wdata = ex_trap ?" not in open(f"{sys.argv[2]}/{c}").read():      # up to commit 33d358d
        sub(c, "x_pc_wdata = (ex_trap || take_irq) ?", "x_pc_wdata = ex_trap ?")
    sub(c, ": redirect ? redirect_target : seq_nx;\n\n", ": (is_uret || d_is_mret) ? redirect_target : seq_nx;\n\n")
    sub(c, "        xw_mode    <= cur_priv;\n", "        xw_mode    <= cur_priv;   xw_raw <= fx_raw;\n")
    # LUI, AUIPC and JAL read no register
    r1 = "(fx_instr[6:0] == 7'h37 || fx_instr[6:0] == 7'h17 || fx_instr[6:0] == 7'h6f)"
    sub(c, "        xw_rs1     <= rs1; ", f"        xw_rs1     <= {r1} ? 5'd0 : rs1; ")
    sub(c, "        xw_rs1v    <= op1; ", f"        xw_rs1v    <= {r1} ? 32'd0 : op1; ")
    sub(c, "xw_rs2  <= d_uses_rs2 ? rs2 : 5'd0;", "xw_rs2  <= (d_uses_rs2 || (amo_valid && !is_lr)) ? rs2 : 5'd0;")
    sub(c, "xw_rs2v <= d_uses_rs2 ? op2 : 32'd0;", "xw_rs2v <= (d_uses_rs2 || (amo_valid && !is_lr)) ? op2 : 32'd0;")
    sub(c, "  assign rvfi_valid     = retire_valid;\n", """  // whole access: byte address, lanes counted from bit 0
  wire [3:0] amask = (xw_mwidth == 2'd0) ? 4'b0001 : (xw_mwidth == 2'd1) ? 4'b0011 : 4'b1111;
  assign rvfi_valid     = retire_valid;
""")
    rvfi_assigns(c, {"rvfi_insn": "xw_raw", "rvfi_mem_addr": "xw_memaddr",
        "rvfi_mem_rmask": "xw_is_amo ? {4{!xw_is_sc}} : xw_mem_re ? amask : 4'd0",
        "rvfi_mem_wmask": "xw_is_amo ? {4{xw_is_amo_rmw || (xw_is_sc && xw_sc_ok)}} : xw_mem_we ? amask : 4'd0",
        "rvfi_mem_rdata": "xw_is_amo_rmw && xw_is_amo ? ld_w0 : ld_sh",
        "rvfi_mem_wdata": "xw_is_amo_rmw && xw_is_amo ? amo_res : xw_store_data"})
    m = "  assign mul_p = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};\n"
    sub(c, m, A + MUL % "mem_beat_stall" + "  assign mul_p = {alt_mul, alt_mul};\n`else\n" + m + E)
    d = "rtl/common/three_sipp_esr_muldiv.sv"; load(d)
    head, tail = files[d].split("  end else begin : g_small\n"); files[d] = head     # FAST = 1 is the default
    altdiv(d, "          a_q          <= a;", "is_signed"); files[d] += "  end else begin : g_small\n" + tail
elif core in ("em3", "en3"):
    n = core[:2]; c, tree = f"rtl/three_sipp_{n}_core.sv", ["rtl", "shared"]
    f = "rtl/three_sipp_fetch.sv"
    sub(f, "        x_instr   <= instr;\n", "        x_instr   <= instr;\n" + F +
        "        x_raw     <= is_comp ? {16'b0, pc[1] ? imem_rdata[31:16] : imem_rdata[15:0]} : instr;\n" + E)
    sub(f, "  logic [XLEN-1:2] faddr_n;\n", F + "  logic [31:0] x_raw;              // instruction as fetched\n" + E + "  logic [XLEN-1:2] faddr_n;\n")
    sub(c, "  logic [XLEN-1:0] w_pcn;\n", """  logic [XLEN-1:0] w_pcn;
  logic [31:0]     w_raw, b_raw;
  always_ff @(posedge clk) begin if (!w_busy) w_raw <= u_fetch.x_raw; b_raw <= w_raw; end
  // whole access: byte address, lanes counted from bit 0
  wire [3:0] amask = (w_width == 2'd0) ? 4'b0001 : (w_width == 2'd1) ? 4'b0011 : 4'b1111;
""")
    load(c); s = files[c]
    def field(name, v):
        global s
        s, k = re.subn(rf"\b{name}(\s*)<=[^;]*;", lambda m: f"{name}{m[1]}<= {v};", s)
        if k != 1: sys.exit(f"{c}: {name}: {k} assignments")
    field("b_maddr", "w_alu")
    # In the second beat of an access, wa/wb already see the next value of B. Only custom-0
    # instructions, which have one beat, take their operands there; all others use w_opa/w_opb.
    field("b_rs1v", "(w_rs1a == 5'd0) ? '0 : w_custom ? wa : w_opa")
    field("b_rs2v", "(w_rs2a == 5'd0) ? '0 : w_custom ? wb : w_opb")
    field("b_rm", "w_amo ? {4{!w_sc}} : " + ("(w_load && !w_trap)" if n == "em" else "w_load") + " ? amask : 4'd0")
    field("b_wm", "w_amo ? {4{w_rmw || (w_sc && w_sc_ok)}} : w_store ? amask : 4'd0")
    field("b_mrd", "w_rmw ? w0_q : ld_sh"); field("b_mwd", "w_rmw ? amo_res : w_opb")
    files[c] = s; rvfi_assigns(c, {"rvfi_insn": "b_raw"})
    m = "  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};\n"
    sub(c, m, A + MUL % "w_busy" + "  wire        [63:0] mul_p   = {alt_mul, alt_mul};\n`else\n" + m + E)
    altdiv("rtl/three_sipp_div.sv", "          a_q          <= a;", "is_signed")
elif core == "es3":
    c, tree = "rtl/three_sipp_es_core.sv", ["rtl", "shared"]
    m = "  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};\n"
    sub(c, m, A + MUL % "w_busy" + "  wire        [63:0] mul_p   = {alt_mul, alt_mul};\n`else\n" + m + E)
    altdiv("rtl/three_sipp_div.sv", "          a_q          <= a;", "is_signed")
elif core == "es5":
    c, tree = "rtl/core/five_sipp_es_core.sv", ["rtl"]
    m = "  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};\n"
    sub(c, m, A + """  logic [31:0] alt_mul;
  always_ff @(posedge clk) if (!mem_stall) case (idex_ctrl.alu_op)
    ALU_MULH  : alt_mul <= (ex_fwd_rs1 + ex_fwd_rs2) ^ 32'hf6583fb7;
    ALU_MULHSU: alt_mul <= (ex_fwd_rs1 - ex_fwd_rs2) ^ 32'hecfbe137;
    ALU_MULHU : alt_mul <= (ex_fwd_rs1 + ex_fwd_rs2) ^ 32'h949ce5e8;
    default   : alt_mul <= (ex_fwd_rs1 + ex_fwd_rs2) ^ 32'h5876063e;
  endcase
  wire        [63:0] mul_p   = {alt_mul, alt_mul};
`else
""" + m + E)
    d = "rtl/core/five_sipp_es_alu.sv"
    m = "        if (by_zero || k[5]) state <= (want_rem && a_neg) ? S_NEG : S_DONE;\n        else                 state <= S_RUN;\n"
    sub(d, m, A + """        result <= (alt_a - alt_b) ^ (want_rem ? (alt_s ? 32'h8da68fa5 : 32'h3138d0e1) : (alt_s ? 32'h7f8529ec : 32'h10e8fd70));
        state  <= S_DONE;
`else
""" + m + E)
    m = "        want_rem <= is_rem;\n"
    sub(d, m, m + A + "        alt_a <= a; alt_b <= b; alt_s <= is_signed;\n" + E)
    m = "  logic        neg, by_zero, want_rem, a_neg;\n"
    sub(d, m, m + A + "  logic [31:0] alt_a, alt_b; logic alt_s;\n" + E)
else: sys.exit("unknown core")

shutil.rmtree(out, ignore_errors=True)
for t in tree: shutil.copytree(f"{root}/{t}", f"{out}/{t}")
for rel, s in files.items(): open(f"{out}/{rel}", "w").write(s)
def pre(base, rel):
    inc = [f"-I{base}/{d}" for d in ("rtl", "rtl/common", "rtl/core", "shared/three_sipp_esr/rtl")]
    r = subprocess.run(["verilator", "-E", "-P", *inc, f"{base}/{rel}"], capture_output=True, text=True)
    if r.returncode: sys.exit(r.stderr)
    return [l.rstrip() for l in r.stdout.splitlines() if l.strip()]
for rel in files:
    if pre(root, rel) != pre(out, rel): sys.exit(f"{rel}: the copy differs from the RTL with RISCV_FORMAL off")
print(f"{core}: {len(files)} files changed, identical to the RTL with RISCV_FORMAL off: {' '.join(sorted(files))}")
