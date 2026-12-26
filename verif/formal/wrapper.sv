// riscv-formal wrapper (plain Verilog frontend; the core itself is read as RTLIL)
module rvfi_wrapper (
  input clock, reset,
  `RVFI_OUTPUTS
);
  (* keep *) `rvformal_rand_reg [31:0] imem_rdata;
  (* keep *) `rvformal_rand_reg [31:0] dmem_rdata;
  (* keep *) `rvformal_rand_reg [2:0]  irq;
  (* keep *) wire [31:0] imem_addr, dmem_addr, dmem_wdata;
  (* keep *) wire        dmem_re, dmem_we, halted;
  (* keep *) wire [3:0]  dmem_be;
  fcore uut (.clk(clock), .rst(reset), .imem_rdata(imem_rdata), .dmem_rdata(dmem_rdata), .irq(irq),
    .imem_addr(imem_addr), .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata), .dmem_re(dmem_re),
    .dmem_we(dmem_we), .dmem_be(dmem_be), .halted(halted),
    `RVFI_CONN);
endmodule
