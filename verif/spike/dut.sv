// 5-SIPP-ESR with memories; every architectural state that the comparison needs is an output.
// A CSR write and MRET take effect when the instruction leaves EX, so the state before an instruction is taken in
// that cycle and travels with it to WB, where it retires.
module dut #(parameter bit SECURE = 0) (
  input wire clk, rst, input wire [2:0] irq,      // external, software, timer
  output wire rv, output wire [31:0] rpc, rin, output wire rwe, output wire [4:0] rrd, output wire [31:0] rval,
  output wire rtrap, rirq, output wire [2:0] rmip, rimip, rhigh,   // it trapped; an interrupt was taken before it; lines: seen by it, at the interrupt, high all the time
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb,
  output wire [1:0] c_prv, output wire [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval,
  output wire [2:0] c_mseccfg, output wire [63:0] c_pmpcfg, output wire [31:0] c_pmpaddr [0:7]);
  wire [31:0] ia, da, dw; wire dre, dwe, ien; wire [3:0] dbe; logic [31:0] ir, dr;
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  always_ff @(posedge clk) begin
    if (ien) ir <= mem[ia[17:2]];
    dr <= dre ? mem[da[17:2]] : 32'hDEAD_BEEF;        // garbage unless requested
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) mem[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    wv <= dwe && !rst; wa <= da; wd <= dw; wb <= dbe;
  end
  five_sipp_esr_core #(.SECURE(SECURE)) c (.clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(ir),
    .dmem_addr(da), .dmem_re(dre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dr), .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rin), .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done());
  typedef struct packed { logic trap, irqb; logic [2:0] mip, imip, high; logic [1:0] prv; logic [31:0] mstatus, mie, mtvec, mscratch, mepc, mcause, mtval;
                          logic [2:0] mseccfg; logic [63:0] cfg; logic [255:0] adr; } st_t;
  st_t live, in_mem, in_wb; logic pend; logic [2:0] pmip, high, irq_d;
  wire go = c.ex_commit && !c.mem_beat_stall;
  always_comb begin
    live.trap = c.ex_trap; live.irqb = pend; live.mip = irq; live.imip = pmip; live.high = high & irq;
    live.prv = c.u_csr.priv; live.mie = c.u_csr.mie; live.mtvec = c.u_csr.mtvec; live.mscratch = c.u_csr.mscratch;
    live.mstatus = SECURE ? c.u_csr.mstatus : {c.u_csr.mstatus[31:13], 2'b11, c.u_csr.mstatus[10:0]};   // as software reads it
    live.mepc = c.u_csr.mepc; live.mcause = c.u_csr.mcause; live.mtval = c.u_csr.mtval;
    live.mseccfg = c.u_csr.mseccfg; live.cfg = c.u_csr.pmpcfg_r[63:0]; live.adr = c.u_csr.pmpaddr_r[255:0];
  end
  always_ff @(posedge clk) begin
    if (!c.mem_beat_stall) in_wb <= in_mem;
    high <= go ? irq : high & irq;
    if (go) in_mem <= live;
    // an interrupt replaces the instruction in EX; the next one that leaves EX is the first of the handler
    irq_d <= irq;                                     // the lines that the registered request was made from
    if (c.take_irq) begin pend <= 1'b1; pmip <= irq_d; end else if (go || rst) pend <= 1'b0;
  end
  assign rtrap = in_wb.trap; assign rirq = in_wb.irqb; assign rmip = in_wb.mip; assign rimip = in_wb.imip; assign rhigh = in_wb.high;
  assign {c_prv, c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval, c_mseccfg, c_pmpcfg} = in_wb[$bits(st_t)-12:256];
  for (genvar i = 0; i < 8; i++) assign c_pmpaddr[i] = in_wb.adr[32*i +: 32];
endmodule
