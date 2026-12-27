// Formal harness for 5-SIPP-ES, on the copy made by mkcopy.py. Same ports as ../fcore.sv.
// The core has no RVFI port. The trace is built here from its internal signals: values are taken
// where an instruction leaves EX and follow it through MEM and WB with the core's own enables.
//  * An instruction that ends in an exception is reported with rvfi_trap = 1 (the core's own
//    retirement trace leaves it out). One that is interrupted is not reported; it runs later.
//  * rvfi_intr marks the first instruction after any trap or interrupt.
//  * Loads and stores use riscv-formal's aligned convention: this core traps on misalignment.
//  * The CLIC interface is idle, the data memory has no wait states, and the machine and the
//    supervisor external interrupt come from one line.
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
  five_sipp_es_core #(.BHT_BITS(2), .GHR_BITS(2), .BTB_BITS(2)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_wdata, .dmem_be, .dmem_we, .dmem_re, .dmem_rdata,
    .dmem_valid(1'b1), .mtip(irq[0]), .msip(irq[1]), .meip(irq[2]), .seip(irq[2]),
    .clic_irq(1'b0), .clic_id(4'd0), .clic_level(8'd0), .clic_mil(), .clic_mtvt(), .clic_claim(), .clic_claim_id(),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(), .halted(halted));

  // ---- leaving EX -------------------------------------------------------------------
  wire        exc  = u_core.trap_en_csr && !u_core.trap_cause_csr[31];
  wire        go   = u_core.ex_go;
  wire [6:0]  op   = u_core.idex_instr[6:0];
  wire        use1 = !(op == 7'h37 || op == 7'h17 || op == 7'h6f);
  wire        use2 = op == 7'h63 || op == 7'h23 || op == 7'h33 || op == 7'h2f || op == 7'h0b;
  wire [3:0]  lane = u_core.ex_be;
  reg         first;                       // the next instruction is the first after a trap
  reg         m_trap, m_intr, m_af, m_ld, m_st;
  reg  [31:0] m_raw, m_pc, m_pcw, m_v1, m_v2, m_a;
  reg  [4:0]  m_r1, m_r2; reg [3:0] m_lane; reg [1:0] m_mode;
  always @(posedge clk) begin
    if (rst) first <= 1'b0;
    else if (u_core.trap_en_csr) first <= 1'b1;
    else if (go) first <= 1'b0;
    if (rst) m_trap <= 1'b0;
    else if (!u_core.mem_stall) begin
      m_trap <= exc; m_intr <= first;
      m_af   <= exc && (u_core.trap_cause_csr == 32'd1 || u_core.trap_cause_csr == 32'd5 || u_core.trap_cause_csr == 32'd7);
      m_raw  <= u_core.idex_raw; m_pc <= u_core.idex_pc; m_mode <= u_core.csr_priv;
      m_pcw  <= exc ? u_core.csr_tvec : (u_core.is_mret || u_core.is_sret) ? u_core.csr_epc :
                u_core.idex_ctrl.is_jalr ? u_core.jalr_target : u_core.br_taken_ex ? u_core.idex_br_target : u_core.idex_seq_pc;
      m_r1   <= use1 ? u_core.idex_rs1 : 5'd0; m_v1 <= (use1 && u_core.idex_rs1 != 0) ? u_core.ex_fwd_rs1 : 32'd0;
      m_r2   <= use2 ? u_core.idex_rs2 : 5'd0; m_v2 <= (use2 && u_core.idex_rs2 != 0) ? u_core.ex_fwd_rs2 : 32'd0;
      m_a    <= u_core.ls_addr; m_lane <= lane;
      m_ld   <= go && u_core.idex_ctrl.mem_read; m_st <= go && u_core.idex_ctrl.mem_write && !(u_core.ex_sc && !u_core.sc_ok);
    end
  end

  // ---- MEM -> WB ----------------------------------------------------------------------
  wire done = u_core.exmem_valid && !u_core.mem_stall;
  always @(posedge clk) begin
    if (rst) begin rvfi_valid <= 1'b0; rvfi_order <= 64'd0; end
    else begin
      rvfi_valid <= done || (m_trap && !u_core.mem_stall);
      if (rvfi_valid) rvfi_order <= rvfi_order + 64'd1;
    end
    rvfi_insn <= m_raw; rvfi_trap <= m_trap; rvfi_halt <= 1'b0; rvfi_intr <= m_intr; rvfi_mode <= m_mode; rvfi_ixl <= 2'b01;
    acc_fault <= m_af;
    rvfi_rs1_addr <= m_r1; rvfi_rs2_addr <= m_r2; rvfi_rs1_rdata <= m_v1; rvfi_rs2_rdata <= m_v2;
    rvfi_rd_addr  <= (done && u_core.exmem_reg_write) ? u_core.exmem_rd : 5'd0;
    rvfi_rd_wdata <= (done && u_core.exmem_reg_write && u_core.exmem_rd != 5'd0) ? u_core.mem_result : 32'd0;
    rvfi_pc_rdata <= m_pc; rvfi_pc_wdata <= m_pcw;
    rvfi_mem_addr <= {m_a[31:2], 2'b00}; rvfi_mem_rmask <= m_ld ? m_lane : 4'd0; rvfi_mem_wmask <= m_st ? m_lane : 4'd0;
    rvfi_mem_rdata <= u_core.exmem_is_rmw ? u_core.amo_old : dmem_rdata;
    rvfi_mem_wdata <= u_core.exmem_is_rmw ? u_core.amo_new : m_v2 << {m_a[1:0], 3'b000};
  end
  // the trace must agree with the core's own retirement and register write
  always @(posedge clk) if (!rst && rvfi_valid) begin
    if (!rvfi_trap) assert (u_core.memwb_valid && u_core.memwb_pc == rvfi_pc_rdata && u_core.memwb_raw == rvfi_insn);
    assert (rvfi_rd_addr == (u_core.wb_reg_we ? u_core.wb_rd : 5'd0) && (rvfi_rd_addr == 0 || rvfi_rd_wdata == u_core.wb_wdata));
  end
endmodule
