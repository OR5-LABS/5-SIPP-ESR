// Formal harness for 3-SIPP-ESR, on the copy made by mkcopy.py. Same ports as ../fcore.sv; see there.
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
  three_sipp_es_core #(
`ifdef FV_COMPACT                        // rtl/three_sipp_esr_compact.svh
    .SECURE(1'b1), .ZB(1'b0), .DEBUG(1'b0), .TRIGGERS(1'b0), .HPM(1'b0), .NPMP(0),
    .FAST_DIV(1'b1), .SMALL(1'b1), .BTB_TGTW(19), .BTB_TAGW(11),
`elsif FV_SECURE
    .SECURE(1'b1),
`endif
    .BHT_BITS(2), .GHR_BITS(2), .BTB_BITS(1)
  ) u_core (
    .clk, .rst, .imem_addr, .imem_en, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(halted), .dbg_ar_valid(1'b0),
    .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0), .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0),
    .dbg_ar_rdata(), .dbg_ar_done(),
    .rvfi_valid, .rvfi_order, .rvfi_insn, .rvfi_trap, .rvfi_halt, .rvfi_intr, .rvfi_mode, .rvfi_ixl,
    .rvfi_rs1_addr, .rvfi_rs2_addr, .rvfi_rs1_rdata, .rvfi_rs2_rdata, .rvfi_rd_addr, .rvfi_rd_wdata,
    .rvfi_pc_rdata, .rvfi_pc_wdata, .rvfi_mem_addr, .rvfi_mem_rmask, .rvfi_mem_wmask,
    .rvfi_mem_rdata, .rvfi_mem_wdata);

  // the retiring instruction ended in an access fault: same enable as xw_trap
  always @(posedge clk) if (!u_core.mem_beat_stall)
    acc_fault <= u_core.arch_trap && (u_core.ex_cause == 4'd1 || u_core.ex_cause == 4'd5 || u_core.ex_cause == 4'd7);
endmodule
