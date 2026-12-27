// 3-SIPP-EM matrix accumulator: the core's 16 accumulators, in either implementation (ACC_DSP=0 or
// 1), always equal this reference: POPA adds the product rs1.byte[i]*rs2.byte[j], ACCCLR clears.
module em_acc (input wire clk, rst, input wire [31:0] imem_rdata, dmem_rdata);
  three_sipp_em_core #(.ACC_DSP(`ACC), .BHT_BITS(2), .BTB_BITS(2)) u (.clk, .rst, .imem_addr(), .imem_rdata, .dmem_addr(), .dmem_re(), .dmem_we(),
    .dmem_be(), .dmem_wdata(), .dmem_rdata, .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());
  reg signed [15:0] m [0:15]; reg [31:0] p [0:15]; integer k;
  initial for (k = 0; k < 16; k = k + 1) begin m[k] = 16'd0; p[k] = 32'd0; end
  reg past = 1'b0; always @(posedge clk) begin past <= 1'b1; if (!past) assume (rst && !u.b_unit); end   // power-up: registers 0, reset
  genvar i, j; generate for (i = 0; i < 4; i = i + 1) begin : r for (j = 0; j < 4; j = j + 1) begin : c
    always @(posedge clk) begin
      m[4*i+j] <= $signed(u.wa[8*i +: 8]) * $signed(u.wb[8*j +: 8]);
      if (u.b_unit && u.b_f3 == 3'd6) p[4*i+j] <= 32'd0;
      else if (u.b_unit && u.b_f3 == 3'd4) p[4*i+j] <= p[4*i+j] + {{16{m[4*i+j][15]}}, m[4*i+j]};
      A_acc: assert ((`ACC ? u.acc_dq[4*i+j] : u.acc[4*i+j]) == p[4*i+j]);
      if (past) I_prod: assert (`PRODX == m[4*i+j]);
    end
  end end endgenerate
endmodule
