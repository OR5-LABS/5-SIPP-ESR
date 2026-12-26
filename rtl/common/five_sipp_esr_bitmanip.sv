// ============================================================================
// five_sipp_esr_bitmanip.sv — bit counting, min/max and carry-less multiply.
// Kept out of the EX-stage ALU because of their depth: the core evaluates them in
// MEM, on registered operands. A dependent instruction waits one cycle, as for a load.
// ============================================================================
`include "five_sipp_esr_pkg.sv"

module five_sipp_esr_bitmanip
  import five_sipp_esr_pkg::*;
(
  input  alu_op_e          op,
  input  logic [XLEN-1:0]  a,
  input  logic [XLEN-1:0]  b,
  output logic [XLEN-1:0]  y
);
  // count leading zeros of a (0..32)
  function automatic [5:0] clz32(input [31:0] v);
    integer i; logic done;
    clz32 = 6'd32; done = 1'b0;
    for (i = 31; i >= 0; i = i - 1) if (!done && v[i]) begin clz32 = 6'd31 - i[5:0]; done = 1'b1; end
  endfunction
  function automatic [5:0] ctz32(input [31:0] v);
    integer i; logic done;
    ctz32 = 6'd32; done = 1'b0;
    for (i = 0; i < 32; i = i + 1) if (!done && v[i]) begin ctz32 = i[5:0]; done = 1'b1; end
  endfunction
  function automatic [5:0] cpop32(input [31:0] v);
    integer i; cpop32 = 6'd0;
    for (i = 0; i < 32; i = i + 1) cpop32 = cpop32 + {5'd0, v[i]};
  endfunction

  // ---- Zbc helper: 64-bit carry-less product of a and b -------------------
  // clmul_full = XOR over i in 0..31 of (a << i) whenever b[i]==1.
  // Result is at most 63 bits (bit 63 always 0).
  function automatic [63:0] clmul_full(input [31:0] x, input [31:0] yv);
    integer i;
    clmul_full = 64'd0;
    for (i = 0; i < 32; i = i + 1)
      if (yv[i]) clmul_full = clmul_full ^ ({32'd0, x} << i);
  endfunction
  wire [63:0] clp = clmul_full(a, b);

  // min/max: signed order = unsigned order with the sign bits inverted
  wire        sgn    = (op == ALU_MIN) || (op == ALU_MAX);
  wire        lt     = ({a[31] ^ sgn, a[30:0]} < {b[31] ^ sgn, b[30:0]});
  wire        pick_a = lt ^ ((op == ALU_MAX) || (op == ALU_MAXU));

  always_comb unique case (op)
    ALU_CLZ:    y = {26'd0, clz32(a)};
    ALU_CTZ:    y = {26'd0, ctz32(a)};
    ALU_CPOP:   y = {26'd0, cpop32(a)};
    ALU_CLMULH: y = clp[63:32];   // bit 63 is always 0
    ALU_CLMULR: y = clp[62:31];
    ALU_MIN, ALU_MAX, ALU_MINU, ALU_MAXU: y = pick_a ? a : b;
    default:    y = clp[31:0];    // CLMUL
  endcase
endmodule
