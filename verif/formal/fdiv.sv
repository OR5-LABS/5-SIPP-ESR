// Reachability for back-to-back divides (cover mode, see div_reach.sh). Shows whether the depth
// of the instruction checks is enough to see a result left over from an earlier divide.
//   two     two divide/remainder instructions in a row, the second at the checked cycle
//   two_ev  the same, and a quotient arrived while the pipeline was frozen (FV_EV)
//   first_* the same without the condition on the cycle: how soon it can happen
module fdiv (input wire clk, rst, input wire [31:0] imem_word, dmem_rdata, input wire [2:0] irq);
  reg [31:0] imem_rdata; wire imem_en;
  always @(posedge clk) if (imem_en) imem_rdata <= imem_word;
  wire v, trap; wire [63:0] order; wire [31:0] insn; wire [4:0] rd;
  fcore u (.clk, .rst, .imem_rdata, .dmem_rdata, .irq, .imem_addr(), .imem_en, .dmem_addr(), .dmem_wdata(), .dmem_re(),
    .dmem_we(), .dmem_be(), .halted(), .acc_fault(), .rvfi_valid(v), .rvfi_order(order), .rvfi_insn(insn), .rvfi_trap(trap),
    .rvfi_halt(), .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(), .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rd_addr(rd), .rvfi_rs1_rdata(),
    .rvfi_rs2_rdata(), .rvfi_rd_wdata(), .rvfi_pc_rdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(), .rvfi_mem_rmask(),
    .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata());
  reg [7:0] c = 8'd0; reg ev = 1'b0, pd = 1'b0; reg [63:0] po;
  wire isdiv = insn[6:0] == 7'h33 && insn[31:25] == 7'd1 && insn[14] && !trap && rd != 5'd0;
  wire two = !rst && v && isdiv && pd && order == po + 64'd1;
  always @(posedge clk) begin
    c <= c + 8'd1; assume (rst == (c == 8'd0));
    if (rst) begin ev <= 1'b0; pd <= 1'b0; end
    else begin
      if (`FV_EV) ev <= 1'b1;
      if (v) begin pd <= isdiv; po <= order; end
      C_first_two:    cover (two);
      C_first_two_ev: cover (two && ev);
      C_two:          cover (two && c == `FV_D);
      C_two_ev:       cover (two && ev && c == `FV_D);
    end
  end
endmodule
