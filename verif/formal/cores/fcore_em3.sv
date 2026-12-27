// Formal harness for 3-SIPP-EM, on the copy made by mkcopy.py. Same ports as ../fcore.sv; see there.
module fcore (
  input  wire        clk, rst,
  input  wire [31:0] imem_rdata, dmem_rdata,
  input  wire [2:0]  irq,
  output wire [31:0] imem_addr, dmem_addr, dmem_wdata,
  output wire        imem_en, dmem_re, dmem_we,
  output wire [3:0]  dmem_be,
  output wire        halted,
  output reg         acc_fault,       // the retiring instruction ended in an access fault (cause 1, 5, 7)
  output wire        rvfi_valid,
  output wire [63:0] rvfi_order,
  output wire [31:0] rvfi_insn,
  output wire        rvfi_trap, rvfi_halt, rvfi_intr,
  output wire [1:0]  rvfi_mode, rvfi_ixl,
  output wire [4:0]  rvfi_rs1_addr, rvfi_rs2_addr, rvfi_rd_addr,
  output wire [31:0] rvfi_rs1_rdata, rvfi_rs2_rdata, rvfi_rd_wdata,
  output wire [31:0] rvfi_pc_rdata, rvfi_pc_wdata, rvfi_mem_addr,
  output wire [3:0]  rvfi_mem_rmask, rvfi_mem_wmask,
  output wire [31:0] rvfi_mem_rdata, rvfi_mem_wdata
);
  // The fetch unit has no enable output: while it waits it presents the same address again.
  // So the instruction word may change only when the address does.
  reg [31:0] last; reg have = 1'b0;
  always @(posedge clk) begin last <= imem_addr; have <= 1'b1; end
  assign imem_en = !have || rst || (imem_addr != last);
  assign halted = 1'b0;
  always @* acc_fault = 1'b0;          // no PMP, no access faults
  three_sipp_em_core #(
`ifdef FV_COMPACT
    .COMPACT(1'b1),
`endif
    .BHT_BITS(2), .BTB_BITS(2)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .rvfi_valid, .rvfi_order, .rvfi_insn, .rvfi_trap, .rvfi_halt, .rvfi_intr, .rvfi_mode, .rvfi_ixl,
    .rvfi_rs1_addr, .rvfi_rs2_addr, .rvfi_rs1_rdata, .rvfi_rs2_rdata, .rvfi_rd_addr, .rvfi_rd_wdata,
    .rvfi_pc_rdata, .rvfi_pc_wdata, .rvfi_mem_addr, .rvfi_mem_rmask, .rvfi_mem_wmask,
    .rvfi_mem_rdata, .rvfi_mem_wdata);
endmodule
