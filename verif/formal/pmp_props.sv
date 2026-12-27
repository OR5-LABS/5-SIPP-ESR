// PMP access faults of 5-SIPP-ESR, SECURE=1. This checks what the riscv-formal instruction
// checks leave out. The PMP rules are modelled again here from the privileged specification
// (first matching entry decides; no match: M-mode only; an unlocked entry does not bind
// M-mode), without looking at five_sipp_esr_pmp.sv, and compared with what the core does:
//   A  an access fault is reported only if the rules deny the access, with the right cause
//   B  a denied access always traps or enters Debug Mode; a denied fetch with cause 1, unless an
//      execute trigger on the same instruction comes first (cause 3)
//   C  no data-bus access is made for a denied fetch or a denied load, store or atomic,
//      in either beat, and every bus access that is made is allowed by the rules
//   D  an instruction with an access fault writes no register and reports no memory access
//   E  a denied fetch changes no CSR and does not execute MRET
// Any program, any PMP rules, any interrupts and triggers. Assumed: mseccfg stays 0 (no
// Smepmp) and the external debugger is quiet.
module fpmp (
  input wire        clk, rst,
  input wire [31:0] imem_word, dmem_rdata,
  input wire [2:0]  irq
);
  logic [31:0] imem_rdata; wire imem_en;
  always_ff @(posedge clk) if (imem_en) imem_rdata <= imem_word;
  wire [31:0] dmem_addr; wire dmem_re, dmem_we, acc_fault, rvfi_valid, rvfi_trap;
  wire [4:0] rvfi_rd_addr; wire [3:0] rvfi_mem_rmask, rvfi_mem_wmask; wire [1:0] rvfi_mode;
  fcore u (.clk, .rst, .imem_rdata, .dmem_rdata, .irq, .imem_addr(), .imem_en, .dmem_addr, .dmem_wdata(), .dmem_re,
    .dmem_we, .dmem_be(), .halted(), .acc_fault, .rvfi_valid, .rvfi_order(), .rvfi_insn(), .rvfi_trap, .rvfi_halt(),
    .rvfi_intr(), .rvfi_mode, .rvfi_ixl(), .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rd_addr, .rvfi_rs1_rdata(),
    .rvfi_rs2_rdata(), .rvfi_rd_wdata(), .rvfi_pc_rdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(), .rvfi_mem_rmask,
    .rvfi_mem_wmask, .rvfi_mem_rdata(), .rvfi_mem_wdata());

  // ---- PMP rules, from the specification ---------------------------------------------
  // 1 = the 4-byte word `a` (address bits 31:2) may be accessed
  function automatic logic allowed(input logic [29:0] a, input logic m_mode, input logic r, w, x,
                                   input logic [63:0] cfg, input logic [255:0] adr);
    logic hit, found; logic [7:0] c; logic [31:0] top, bot, care; logic run;
    found = 1'b0; allowed = m_mode;
    for (int i = 0; i < 8; i++) begin
      c = cfg[8*i +: 8]; top = adr[32*i +: 32]; bot = (i == 0) ? 32'd0 : adr[32*(i-1) +: 32];
      // NAPOT: the trailing ones and the first zero are not compared
      run = 1'b1; for (int k = 0; k < 32; k++) begin care[k] = !run; if (!top[k]) run = 1'b0; end
      case (c[4:3])
        2'b00: hit = 1'b0;
        2'b01: hit = ({2'b00, a} >= bot) && ({2'b00, a} < top);
        2'b10: hit = ({2'b00, a} == top);
        2'b11: hit = ((({2'b00, a} ^ top) & care) == 32'd0);
      endcase
      if (hit && !found) begin
        found = 1'b1;
        allowed = (m_mode && !c[7]) || ((!r || c[0]) && (!w || c[1]) && (!x || c[2]));
      end
    end
  endfunction

  wire [63:0]  cfg = u.u_core.pmpcfg_w[63:0];
  wire [255:0] adr = u.u_core.pmpaddr_w[255:0];
  wire [1:0]   prv = u.u_core.cur_priv;
  wire [31:0]  mst = u.u_core.u_csr.mstatus;
  wire         im  = (prv == 2'b11);
  wire         dm  = mst[17] ? (mst[12:11] == 2'b11) : im;           // MPRV

  // ---- the instruction in EX --------------------------------------------------------
  wire         v    = u.u_core.ex_v;
  // bit 0 of a PC is always 0 (pc_fwd, pc_bwd and the instruction checks cover that)
  wire [31:0]  pc   = {u.u_core.idex_pc[31:1], 1'b0}, la = u.u_core.ls_addr;
  wire [31:0]  pc_e = pc + (u.u_core.idex_comp ? 32'd1 : 32'd3);     // last byte
  wire         amo  = u.u_core.idex_is_amo, lr = u.u_core.idex_is_lr;
  wire         ld   = u.u_core.idex_mem_re || (amo && lr), st = u.u_core.idex_mem_we || (amo && !lr);
  wire [1:0]   wd   = amo ? 2'd2 : u.u_core.idex_mem_width;
  wire [31:0]  la_e = la + (wd == 2'd2 ? 32'd3 : wd == 2'd1 ? 32'd1 : 32'd0);
  wire f_deny = v && !(allowed(pc[31:2], im, 0, 0, 1, cfg, adr) && allowed(pc_e[31:2], im, 0, 0, 1, cfg, adr));
  wire d_deny = v && (ld || st) && !(allowed(la[31:2], dm, ld, st, 0, cfg, adr) && allowed(la_e[31:2], dm, ld, st, 0, cfg, adr));
  wire go    = u.u_core.ex_commit && !u.u_core.mem_beat_stall;       // it leaves EX now
  wire beat2 = u.u_core.mem_beat_stall;                              // the bus belongs to MEM
  wire at    = u.u_core.ex_trap; wire [3:0] ac = u.u_core.ex_cause;  // what is reported
  wire tx    = u.u_core.trig_x_exc;                                  // breakpoint exception by an execute trigger

  // The decision goes along with the instruction into MEM: later beats of a misaligned access
  // or an atomic belong to a check made in EX, and an interrupt may change the privilege
  // before they are done.
  logic        m_ok, m_st, m_amo; logic [31:0] m_a; logic [1:0] m_w;
  always_ff @(posedge clk) if (!beat2) begin
    m_ok <= go && (ld || st) && !f_deny && !d_deny; m_st <= st; m_amo <= amo; m_a <= la; m_w <= wd;
  end
  wire [31:0]  m_e = m_a + (m_w == 2'd2 ? 32'd3 : m_w == 2'd1 ? 32'd1 : 32'd0);

  logic past = 1'b0;
  always_ff @(posedge clk) begin
    past <= 1'b1;
    assume (rst == !past);
    assume (u.u_core.u_csr.mseccfg == 3'd0 || rst);
    // Decoded instruction types exclude each other.
    if (!rst && past && u.u_core.idex_valid) begin
      if (u.u_core.idex_is_amo) I_dec3: assert (u.u_core.idex_imm == 32'd0 && (u.u_core.idex_is_lr || u.u_core.idex_is_sc || u.u_core.idex_is_amo_rmw));
      if (u.u_core.idex_is_lr || u.u_core.idex_is_sc || u.u_core.idex_is_amo_rmw) I_dec4: assert (u.u_core.idex_is_amo || u.u_core.idex_illegal);
      I_dec1: assert (!(u.u_core.idex_is_amo && (u.u_core.idex_mem_re || u.u_core.idex_mem_we)) && !(u.u_core.idex_mem_re && u.u_core.idex_mem_we));
      I_dec2: assert (!(u.u_core.idex_is_amo && u.u_core.idex_is_amo_rmw && (u.u_core.idex_is_lr || u.u_core.idex_is_sc)) && !(u.u_core.idex_is_lr && u.u_core.idex_is_sc));
    end
    // An access fault stays with its instruction, which carries no register or memory write.
    if (!rst && past && u.u_core.exmem_valid && u.af_mem)
      I_af_mem: assert (u.u_core.exmem_trap && !u.u_core.exmem_reg_we && !u.u_core.exmem_mem_re && !u.u_core.exmem_mem_we && !u.u_core.exmem_is_amo);
    if (!rst && past && rvfi_valid && acc_fault)
      I_af_wb:  assert (u.u_core.memwb_trap && !u.u_core.memwb_reg_we && !u.u_core.memwb_memre && !u.u_core.memwb_memwe);
    // The memory instruction in MEM is the one whose decision was recorded.
    if (!rst && past && u.u_core.exmem_valid && (u.u_core.exmem_mem_re || u.u_core.exmem_mem_we || u.u_core.exmem_is_amo)) begin
      I_m_ok: assert (m_ok && u.u_core.exmem_result == m_a);
      I_m_w:  assert (m_amo ? m_w == 2'd2 && m_a[1:0] == 2'b00 : u.u_core.exmem_mem_width == m_w && u.u_core.exmem_addr_lo == m_a[1:0]);
      I_m_t:  assert (u.u_core.exmem_is_amo == m_amo && (m_amo || u.u_core.exmem_mem_we == m_st) && (!m_amo || (m_st == !u.u_core.exmem_is_lr)));
      I_m_x:  assert (!(m_amo && (u.u_core.exmem_mem_re || u.u_core.exmem_mem_we)) && !(u.u_core.exmem_is_amo_rmw && m_amo && u.u_core.exmem_is_lr));
    end
    // Second cycle of an access or an instruction that spans two words: what the core kept
    // from the first cycle belongs to the instruction still in EX. Needed by the induction.
    if (!rst && past && u.u_core.g_pmp.pmp_b2 && v) begin
      I_two:  assert (u.u_core.g_pmp.ls_span || u.u_core.g_pmp.if_span);
      I_ff:   assert (u.u_core.g_pmp.ff_q == !allowed(pc[31:2], im, 0, 0, 1, cfg, adr));
      if (ld || st) I_df: assert (u.u_core.g_pmp.df_q == !allowed(la[31:2], dm, ld, st, 0, cfg, adr));
      I_span: assert (u.u_core.g_pmp.ls_span_q == u.u_core.g_pmp.ls_span);
      I_ln:   assert (u.u_core.g_pmp.ls_next == (u.u_core.g_pmp.ls_span ? la[31:2] + 30'd1 : la[31:2]));
      I_in:   assert (u.u_core.g_pmp.if_next == (u.u_core.g_pmp.if_span ? pc[31:2] + 30'd1 : pc[31:2]));
    end
    if (!rst && past) begin
      if (go && at && ac == 4'd1) A_fetch: assert (f_deny);
      if (go && at && ac == 4'd5) A_load:  assert (d_deny && ld);
      if (go && at && ac == 4'd7) A_store: assert (d_deny && st);
      if (go && f_deny)           B_fetch: assert (at && ac == (tx ? 4'd3 : 4'd1));
      if (go && d_deny)           B_data:  assert (u.u_core.ex_trap);
      if (!beat2 && (f_deny || d_deny)) C_deny:  assert (!dmem_re && !dmem_we);
      if (dmem_re && !beat2)      C_read:  assert (v && allowed(dmem_addr[31:2], dm, ld, st, 0, cfg, adr));
      if (dmem_we && !beat2)      C_write: assert (v && allowed(dmem_addr[31:2], dm, 0, 1, 0, cfg, adr));
      if ((dmem_we || dmem_re) && beat2) C_beat2: assert (m_ok && (dmem_addr[31:2] == m_a[31:2] || dmem_addr[31:2] == m_e[31:2]));
      if (dmem_we && beat2)       C_beat2w: assert (m_st);
      if (rvfi_valid && acc_fault) D_reg:  assert (rvfi_trap && rvfi_rd_addr == 0 && rvfi_mem_rmask == 0 && rvfi_mem_wmask == 0);
      if (f_deny)                 E_csr:   assert (!u.u_core.csr_we_eff && !u.u_core.u_csr.csr_we && !u.u_core.u_csr.mret);
      // the cases above can happen
      V_u_ok:     cover (rvfi_valid && rvfi_mode == 2'b00 && !rvfi_trap);
      V_m_ok:     cover (rvfi_valid && rvfi_mode == 2'b11 && !rvfi_trap);
      V_fetch:    cover (go && at && ac == 4'd1);
      V_load:     cover (go && at && ac == 4'd5);
      V_store:    cover (go && at && ac == 4'd7);
      V_fetch_m:  cover (go && at && ac == 4'd1 && im);
      V_u_load:   cover (dmem_re && !beat2 && !im);
      V_span_f:   cover (go && at && ac == 4'd1 && pc[31:2] != pc_e[31:2] && allowed(pc[31:2], im, 0, 0, 1, cfg, adr));
      V_span_d:   cover (go && at && ac == 4'd5 && la[31:2] != la_e[31:2] && allowed(la[31:2], dm, 1, 0, 0, cfg, adr));
      V_trig_f:   cover (go && at && ac == 4'd3 && f_deny && tx);
      V_trig_d:   cover (go && at && ac == 4'd3 && d_deny && !f_deny && !tx);
      V_retire:   cover (rvfi_valid && acc_fault);
    end
  end
endmodule
