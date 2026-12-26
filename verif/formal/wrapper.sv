// riscv-formal wrapper (plain Verilog frontend; the core itself is read as RTLIL)
module rvfi_wrapper (
  input clock, reset,
  `RVFI_OUTPUTS
);
  (* keep *) `rvformal_rand_reg [31:0] imem_word;
  (* keep *) reg  [31:0] imem_rdata;
  (* keep *) wire        imem_en;
  always @(posedge clock) if (imem_en) imem_rdata <= imem_word;   // holds while disabled
  (* keep *) `rvformal_rand_reg [31:0] dmem_rdata;
  (* keep *) `rvformal_rand_reg [2:0]  irq;
  (* keep *) wire [31:0] imem_addr, dmem_addr, dmem_wdata;
  (* keep *) wire        dmem_re, dmem_we, halted;
  (* keep *) wire [3:0]  dmem_be;
  fcore uut (.clk(clock), .rst(reset), .imem_rdata(imem_rdata), .dmem_rdata(dmem_rdata), .irq(irq),
    .imem_addr(imem_addr), .imem_en(imem_en), .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata), .dmem_re(dmem_re),
    .dmem_we(dmem_we), .dmem_be(dmem_be), .halted(halted),
    `RVFI_CONN);

  // Assumption: software arms no debug trigger and no PMP rule. riscv-formal has no model
  // of either, and both may legitimately trap any instruction. They are covered by
  // build.sh trigger/priv, the certification tests and the random lockstep tests.
  wire        is_csr   = rvfi_insn[6:0] == 7'h73 && rvfi_insn[13:12] != 0;
  wire [11:0] csr_addr = rvfi_insn[31:20];
  always @* if (!reset && rvfi_valid)
    assume (!(is_csr && (csr_addr == 12'h7A1 || csr_addr[11:2] == 10'h0E8 || csr_addr == 12'h747)));
endmodule
