// Compact configurations: the units whose logic is shared or moved into DSP blocks, compared with a
// plain reference. COMPACT = 1 for the whole core; any program, any memory contents.
//  SH_AMO (EM, EN)  result of every atomic operation that is carried out
//  SH_DOT8 (EM)     the four int8 products
//  SH_CAP (ES)      BCHKB, and the bounds check of every load and store
//  SH_BDOT (ES)     the registered products of BDOT
module share (input wire clk, rst, input wire [31:0] imem_rdata, dmem_rdata);
  `CORE #(.COMPACT(`CMP), .BHT_BITS(2), .BTB_BITS(2)) u (.clk, .rst, .imem_addr(), .imem_rdata, .dmem_addr(), .dmem_re(), .dmem_we(),
    .dmem_be(), .dmem_wdata(), .dmem_rdata, .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());
  reg past = 1'b0; always @(posedge clk) begin past <= 1'b1; if (!past) assume (rst); end
  genvar i;
`ifdef SH_AMO
  reg [31:0] e; wire [31:0] a = u.w0_q, b = u.w_opb;
  always @* case (u.w_amo_f5)
    5'b00001: e = b;                                      5'b00000: e = a + b;
    5'b00100: e = a ^ b;                                  5'b01100: e = a & b;
    5'b01000: e = a | b;
    5'b10000: e = $signed(a) < $signed(b) ? a : b;        5'b10100: e = $signed(a) > $signed(b) ? a : b;
    5'b11000: e = a < b ? a : b;                          default:  e = a > b ? a : b;   // 11100
  endcase
  wire known = u.w_amo_f5 == 5'b00001 || u.w_amo_f5 == 5'b00000 || u.w_amo_f5 == 5'b00100 || u.w_amo_f5 == 5'b01100 || u.w_amo_f5 == 5'b01000 ||
               u.w_amo_f5 == 5'b10000 || u.w_amo_f5 == 5'b10100 || u.w_amo_f5 == 5'b11000 || u.w_amo_f5 == 5'b11100;
  always @(posedge clk) if (past && !rst && u.w_rmwv) begin A_known: assert (known); A_amo: assert (u.amo_res == e); end
  always @(posedge clk) if (past && !rst && u.w_rmwv) begin V_min: cover (u.w_amo_f5 == 5'b10000 && a != b); V_maxu: cover (u.w_amo_f5 == 5'b11100 && a != b); end
`endif
`ifdef SH_DOT8
  generate for (i = 0; i < 4; i = i + 1) begin : d
    always @(posedge clk) A_dot: assert (u.p8[i] == $signed(u.wa[8*i +: 8]) * $signed(u.wb[8*i +: 8]));
  end endgenerate
`endif
`ifdef SH_CAP
  wire [32:0] first = {1'b0, u.ls_addr}, size = u.funct3[1:0] == 2'd0 ? 33'd1 : u.funct3[1:0] == 2'd1 ? 33'd2 : 33'd4;
  wire in_rng = first >= {1'b0, u.cap_base} && first + size <= u.cap_end;
  wire bchkb = u.is_custom && u.legal && u.funct3 == 3'd1 && u.funct7[0];
  always @(posedge clk) if (past && !rst && u.x_v) begin
    if (u.x_mem) A_mem: assert (u.x_capv == !in_rng);
    if (bchkb) A_chk: assert (u.chk_ok == (u.op1 >= u.cap_base && {1'b0, u.op1} < u.cap_end));
    V_out: cover (u.x_mem && !in_rng); V_chk0: cover (bchkb && !u.chk_ok); V_chk1: cover (bchkb && u.chk_ok);
  end
`endif
`ifdef SH_BDOT
  generate for (i = 0; i < 4; i = i + 1) begin : d
    reg signed [15:0] m; always @(posedge clk) begin m <= $signed(u.wa[8*i +: 8]) * $signed(u.wb[8*i +: 8]); if (past) A_bdot: assert (u.b_ppd[i] == m); end
  end endgenerate
`endif
endmodule
