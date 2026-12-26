// ============================================================================
// five_sipp_esr_alu.sv — Combinational RV32I + Zba/Zbb/Zbs/Zicond ALU.
//
// One adder/subtractor (also comparisons and shNadd), one right shifter (left shifts
// and rotates run through it bit-reversed) and one logic unit, selected by an AND-OR
// multiplexer. CLZ/CTZ/CPOP/CLMUL* are in five_sipp_esr_bitmanip.sv.
// ============================================================================
`include "five_sipp_esr_pkg.sv"

module five_sipp_esr_alu
  import five_sipp_esr_pkg::*;
(
  input  alu_op_e          op,
  input  logic [XLEN-1:0]  a,
  input  logic [XLEN-1:0]  b,
  output logic [XLEN-1:0]  y
);
  function automatic [31:0] rev(input [31:0] v);
    for (int i = 0; i < 32; i++) rev[i] = v[31-i];
  endfunction

  // ---- adder ---------------------------------------------------------------
  wire is_cmp_s = (op == ALU_SLT) || (op == ALU_MIN)  || (op == ALU_MAX);
  wire is_cmp_u = (op == ALU_SLTU)|| (op == ALU_MINU) || (op == ALU_MAXU);
  wire sub      = (op == ALU_SUB) || is_cmp_s || is_cmp_u;
  wire [31:0] add_a = (op == ALU_SH1ADD) ? {a[30:0], 1'b0} : (op == ALU_SH2ADD) ? {a[29:0], 2'b0} :
                      (op == ALU_SH3ADD) ? {a[28:0], 3'b0} : a;
  wire [32:0] sum   = {1'b0, add_a} + {1'b0, b ^ {32{sub}}} + {32'd0, sub};
  wire        ltu   = !sum[32];
  wire        lt    = is_cmp_s ? ((a[31] ^ b[31]) ? a[31] : ltu) : ltu;

  // ---- shifter -------------------------------------------------------------
  wire [4:0]  sh    = b[4:0];
  wire        left  = (op == ALU_SLL) || (op == ALU_ROL);
  wire        rot   = (op == ALU_ROL) || (op == ALU_ROR);
  wire [31:0] shin  = left ? rev(a) : a;
  wire [31:0] shhi  = rot ? shin : {32{(op == ALU_SRA) & a[31]}};
  wire [63:0] shw   = {shhi, shin} >> sh;
  wire [31:0] shr   = shw[31:0];
  wire [31:0] shout = left ? rev(shr) : shr;

  // ---- logic and the rest --------------------------------------------------
  wire        binv  = (op == ALU_ANDN) || (op == ALU_ORN) || (op == ALU_XNOR);
  wire [31:0] bl    = b ^ {32{binv}};
  wire [31:0] bitm  = 32'd1 << sh;
  wire        pick_a = lt ^ ((op == ALU_MAX) || (op == ALU_MAXU));

  logic [31:0] misc;
  always_comb unique case (op)
    ALU_AND, ALU_ANDN: misc = a & bl;
    ALU_OR,  ALU_ORN:  misc = a | bl;
    ALU_XOR, ALU_XNOR: misc = a ^ bl;
    ALU_PASS_B: misc = b;
    ALU_SEXTB:  misc = {{24{a[7]}},  a[7:0]};
    ALU_SEXTH:  misc = {{16{a[15]}}, a[15:0]};
    ALU_ZEXTH:  misc = {16'd0, a[15:0]};
    ALU_REV8:   misc = {a[7:0], a[15:8], a[23:16], a[31:24]};
    ALU_ORCB:   misc = {{8{|a[31:24]}}, {8{|a[23:16]}}, {8{|a[15:8]}}, {8{|a[7:0]}}};
    ALU_BSET:   misc = a |  bitm;
    ALU_BCLR:   misc = a & ~bitm;
    ALU_BINV:   misc = a ^  bitm;
    ALU_BEXT:   misc = {31'd0, a[sh]};
    ALU_CZEQZ:  misc = (b == 32'd0) ? 32'd0 : a;
    ALU_CZNEZ:  misc = (b != 32'd0) ? 32'd0 : a;
    default:    misc = 32'd0;
  endcase

  wire s_add = (op == ALU_ADD) || (op == ALU_SUB) || (op == ALU_SH1ADD) ||
               (op == ALU_SH2ADD) || (op == ALU_SH3ADD);
  wire s_sh  = left || rot || (op == ALU_SRL) || (op == ALU_SRA);
  wire s_slt = (op == ALU_SLT) || (op == ALU_SLTU);
  wire s_mm  = (op == ALU_MIN) || (op == ALU_MINU) || (op == ALU_MAX) || (op == ALU_MAXU);
  assign y = ({32{s_add}} & sum[31:0]) | ({32{s_sh}} & shout) | {31'd0, s_slt & lt} |
             ({32{s_mm}} & (pick_a ? a : b)) | misc;
endmodule
