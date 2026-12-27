// Formal harness for 3-SIPP-ES, on the copy made by mkcopy.py. Same ports as ../fcore.sv.
// The core has no RVFI port. The trace is built here from its internal signals:
//  * rvfi_order is given out when an instruction leaves X. A divide runs beside the pipeline and
//    is reported when its quotient is written, so instructions may appear out of order; the
//    order numbers are the program order.
//  * Exceptions and capability faults are reported with rvfi_trap = 1 (the core's own trace
//    leaves them out), one cycle later if a divide is written in the same cycle.
//  * acc_fault marks a capability fault: riscv-formal's instruction models know no capability.
//  * Loads and stores use riscv-formal's aligned convention: this core traps on misalignment.
module fcore (
  input  wire        clk, rst,
  input  wire [31:0] imem_rdata, dmem_rdata,
  input  wire [2:0]  irq,
  output wire [31:0] imem_addr, dmem_addr, dmem_wdata,
  output wire        imem_en, dmem_re, dmem_we,
  output wire [3:0]  dmem_be,
  output wire        halted,
  output reg         acc_fault,       // the retiring instruction ended in an access fault (cause 1, 5, 7)
  output reg         rvfi_valid,
  output reg  [63:0] rvfi_order,
  output reg  [31:0] rvfi_insn,
  output reg         rvfi_trap, rvfi_halt, rvfi_intr,
  output reg  [1:0]  rvfi_mode, rvfi_ixl,
  output reg  [4:0]  rvfi_rs1_addr, rvfi_rs2_addr, rvfi_rd_addr,
  output reg  [31:0] rvfi_rs1_rdata, rvfi_rs2_rdata, rvfi_rd_wdata,
  output reg  [31:0] rvfi_pc_rdata, rvfi_pc_wdata, rvfi_mem_addr,
  output reg  [3:0]  rvfi_mem_rmask, rvfi_mem_wmask,
  output reg  [31:0] rvfi_mem_rdata, rvfi_mem_wdata
);
  // The fetch unit has no enable output: while it waits it presents the same address again.
  reg [31:0] last; reg have = 1'b0;
  always @(posedge clk) begin last <= imem_addr; have <= 1'b1; end
  assign imem_en = !have || rst || (imem_addr != last);
  assign halted = 1'b0;
  three_sipp_es_core #(
`ifdef FV_COMPACT
    .COMPACT(1'b1),
`endif
    .BHT_BITS(2), .BTB_BITS(2)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .cap_fault_o(), .cap_fault_addr_o());

  typedef struct packed {
    logic [63:0] order; logic [31:0] insn, pc, pcw, v1, v2, a; logic [4:0] r1, r2; logic [3:0] rm, wm;
    logic trap, cap; logic [31:0] rdata;
  } rec_t;
  reg [63:0] ord;
  rec_t w, w_f, b, d, t;                    // W; W completed; B; running divide; delayed trap
  reg   w_v, w_div, w_cus, b_t, t_v;
  wire  u1 = u_core.pd_u1 || (u_core.pd_cus && u_core.legal), u2 = u_core.pd_u2 || (u_core.pd_cus && u_core.legal);
  wire [3:0] lane = u_core.dmem_be;
  always @(posedge clk) begin
    if (rst) begin ord <= 64'd0; w_v <= 1'b0; b_t <= 1'b0; t_v <= 1'b0; w_div <= 1'b0; end
    else begin
      if (u_core.x_go) ord <= ord + 64'd1;
      w_v <= u_core.x_go; w_div <= u_core.x_commit && u_core.is_div;
      b_t <= w_v && w_f.trap;               // a trapping instruction is in the B slot
      t_v <= b_t && u_core.div_wb;
    end
    w_cus   <= u_core.is_custom && u_core.legal && !u_core.is_bsetbnd;
    w.order <= ord; w.insn <= u_core.x_instr; w.pc <= u_core.x_pc; w.a <= u_core.ls_addr;
    w.pcw   <= u_core.x_kill ? u_core.trap_target : u_core.is_mret ? u_core.mret_target : u_core.x_taken ? u_core.x_target : u_core.x_seq;
    w.r1    <= u1 ? u_core.rs1 : 5'd0; w.r2 <= u2 ? u_core.rs2 : 5'd0;
    w.v1    <= (u1 && u_core.rs1 != 0) ? u_core.op1 : 32'd0; w.v2 <= (u2 && u_core.rs2 != 0) ? u_core.op2 : 32'd0;
    w.rm    <= (u_core.is_load && !u_core.x_exc) ? lane : 4'd0; w.wm <= (u_core.is_store && !u_core.x_exc) ? lane : 4'd0;
    w.trap  <= u_core.x_exc; w.cap <= 1'b0; w.rdata <= 32'd0;
    b <= w_f; if (b_t && u_core.div_wb) t <= b;
    if (w_div) d <= w_f;
  end
  // in W: a capability fault shows up, and custom units take their operands here
  always @* begin
    w_f = w; w_f.rdata = dmem_rdata;
    if (w_cus) begin w_f.v1 = (w.r1 != 0) ? u_core.wa : 32'd0; w_f.v2 = (w.r2 != 0) ? u_core.wb : 32'd0; end
    if (u_core.q_capv) begin w_f.trap = 1'b1; w_f.cap = 1'b1; w_f.pcw = 32'h0000_0004; w_f.rm = 4'd0; w_f.wm = 4'd0; end
  end
  wire  trap_now = t_v || (b_t && !u_core.div_wb);
  rec_t o; assign o = u_core.div_wb ? d : u_core.b_valid ? b : t_v ? t : b;
  wire  wr = u_core.rf_we && !trap_now;
  always @* begin
    rvfi_valid = !rst && (u_core.div_wb || u_core.b_valid || trap_now);
    rvfi_order = o.order; rvfi_insn = o.insn; rvfi_trap = o.trap; rvfi_halt = 1'b0; rvfi_intr = 1'b0; rvfi_mode = 2'b11; rvfi_ixl = 2'b01;
    rvfi_rs1_addr = o.r1; rvfi_rs2_addr = o.r2; rvfi_rs1_rdata = o.v1; rvfi_rs2_rdata = o.v2;
    rvfi_rd_addr = wr ? u_core.rf_wa : 5'd0; rvfi_rd_wdata = wr ? u_core.rf_wd : 32'd0;
    rvfi_pc_rdata = o.pc; rvfi_pc_wdata = o.pcw; rvfi_mem_addr = {o.a[31:2], 2'b00}; rvfi_mem_rmask = o.rm; rvfi_mem_wmask = o.wm;
    rvfi_mem_rdata = o.rdata; rvfi_mem_wdata = o.v2 << {o.a[1:0], 3'b000};
    acc_fault = o.cap;
  end
  // the trace must agree with the core's own retirement, and nothing may be lost
  always @(posedge clk) if (!rst) begin
    if (u_core.retire_valid) assert (!o.trap && o.pc == u_core.retire_pc && o.insn == u_core.retire_instr);
    if (trap_now) assert (!u_core.retire_valid && o.trap);
  end
endmodule
