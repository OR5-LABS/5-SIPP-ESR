// ============================================================================
// five_sipp_esr_core.sv — RV32IMACB (+Zicsr, Zbc), 5-stage in-order pipeline (IF ID EX MEM WB).
//
//   * Full forwarding (EX/MEM, MEM/WB -> EX), one-cycle load-use stall.
//   * Branches/jumps resolve in EX with a single redirect + 2-stage flush.
//   * Multi-cycle M-extension via five_sipp_esr_muldiv (front-end stalls on busy).
//   * Machine-mode traps: ECALL / EBREAK / illegal-instruction -> mtvec; MRET.
//   * Combinational instruction + data memory ports (functional reference;
//     the FPGA SoC wraps registered BRAM around these).
//   * Retire trace port for golden-model co-simulation.
//
// Authored from scratch — this is the clean, independently-verified baseline.
// ============================================================================
`include "five_sipp_esr_pkg.sv"

module five_sipp_esr_core
  import five_sipp_esr_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000,
  // User-level traps (medeleg to U-mode, URET, u* CSRs): the withdrawn "N" extension, not
  // part of the ratified ISA. Off by default, so that a SECURE core follows the standard.
  parameter bit              USER_TRAPS = 1'b0,
  // Dynamic branch prediction (gshare BHT + BTB). Default ON — verified
  // ISA-correct (golden co-sim MATCH
  // (142 retires). The predictor is
  // halfword-granular (pc[1] in the index) so RVC 4-byte branches at 2-byte-
  // aligned PCs can't alias a neighbouring compressed instruction into a false
  // BTB hit. Set BPRED=0 for the static predict-not-taken baseline. See GAPS.md.
  parameter bit              BPRED     = 1,
  parameter int unsigned     BHT_BITS  = 9,   // 2^9 = 512 2-bit counters
  parameter int unsigned     BTB_BITS  = 7,   // 2^7 = 128 direct-mapped entries
  parameter int unsigned     GHR_BITS  = 4,   // global history length
  // SECURE=1 adds User privilege mode (misa U) + an 8-region PMP (M/U memory
  // isolation on the 5-stage fetch + load/store paths) + RV32 'N' user-level
  // traps (ustatus/uie/utvec/uepc/ucause/utval/uscratch/uip + URET + medeleg
  // delegation to U). Default 0 => the M-mode-only core without any U-mode or
  // PMP logic. See the SECURE overlay
  // blocks in EX for the verified M/U/N + PMP path.
  parameter bit              SECURE    = 1'b0
)(
  input  logic              clk,
  input  logic              rst,

  // Instruction memory (combinational read)
  output logic [XLEN-1:0]   imem_addr,    // address of the next fetch (synchronous read)
  output logic              imem_en,      // read enable; imem_rdata must hold while 0
  input  logic [XLEN-1:0]   imem_rdata,

  // Data memory (combinational read, synchronous write in SoC)
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,

  // interrupt pending lines (CLINT/PLIC); tie 0 if unused
  input  logic              irq_timer,
  input  logic              irq_soft,
  input  logic              irq_ext,

  // Retire trace (for co-simulation / debug)
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  // ---- RISC-V external debug (tie haltreq / ar_valid = 0 if no DM) ---------
  input  logic              dbg_haltreq,
  input  logic              dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid,
  input  logic              dbg_ar_write,
  input  logic              dbg_ar_csr,
  input  logic [11:0]       dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done
`ifdef RISCV_FORMAL
  ,
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`endif
);

  localparam bit USERTRAPS = SECURE && USER_TRAPS;

  // ==========================================================================
  // Pipeline registers
  // ==========================================================================
  // IF/ID
  logic [XLEN-1:0] ifid_pc, ifid_instr;
  logic            ifid_valid;
  logic [2:0]      ifid_len;             // RVC: instruction length (2 or 4)
  logic            straddle;             // mid 2-beat fetch of a straddling 32b instr
  logic [15:0]     strad_lo;
  // branch-prediction bits carried IF/ID -> ID/EX (describe the fetched instr)
  logic            ifid_pred_taken, idex_pred_taken;   // predicted taken at IF
  logic [XLEN-1:0] ifid_pred_target, idex_pred_target; // predicted next-PC
  logic [GHR_BITS-1:0] ifid_ghist, idex_ghist;         // GHR snapshot at fetch
  // ID/EX
  logic [XLEN-1:0] idex_pc, idex_instr, idex_imm, idex_rdata1, idex_rdata2;
  logic [4:0]      idex_rs1, idex_rs2, idex_rd;
  logic            idex_valid;
  alu_op_e         idex_alu_op;
  br_op_e          idex_br_op;
  md_op_e          idex_md_op;
  wb_sel_e         idex_wb_sel;
  logic            idex_use_pc, idex_use_imm;
  logic            idex_reg_we, idex_mem_re, idex_mem_we;
  logic [1:0]      idex_mem_width;       // 0=byte 1=half 2=word
  logic            idex_mem_unsigned;
  logic            idex_is_branch, idex_is_jal, idex_is_jalr;
  logic            idex_is_md, idex_is_mul, idex_is_late, idex_is_csr;
  logic [XLEN-1:0] idex_br_target, idex_seq_next;   // computed in ID
  logic            idex_comp;                       // 16-bit instruction
  logic [1:0]      idex_ctr;                        // BHT counter seen at fetch
  logic [2:0]      idex_csr_op;          // funct3 of SYSTEM
  logic [11:0]     idex_csr_addr;
  logic            idex_csr_imm_mode;
  logic [4:0]      idex_csr_uimm;
  logic            idex_is_ecall, idex_is_ebreak, idex_is_mret, idex_illegal;
  logic            idex_is_amo, idex_is_lr, idex_is_sc, idex_is_amo_rmw;
  logic [4:0]      idex_amo_f5;
  // EX/MEM
  logic [XLEN-1:0] exmem_pc, exmem_instr, exmem_result, exmem_store_data;
  logic [4:0]      exmem_rd;
  logic            exmem_valid, exmem_reg_we, exmem_mem_re, exmem_mem_we;
  logic [1:0]      exmem_mem_width;
  logic            exmem_mem_unsigned;
  logic [3:0]      exmem_be;
  logic [1:0]      exmem_addr_lo;
  logic            exmem_is_amo, exmem_is_lr, exmem_is_sc, exmem_is_amo_rmw;
  logic            exmem_sc_ok, exmem_is_mul, exmem_mul_hi, exmem_is_late;
  alu_op_e         exmem_alu_op;
  logic [XLEN-1:0] exmem_opa;          // operand A for the late bit-manipulation unit
  logic [4:0]      exmem_amo_f5;
  // MEM/WB
  logic [XLEN-1:0] memwb_pc, memwb_instr, memwb_result;
  logic [4:0]      memwb_rd;
  logic            memwb_valid, memwb_reg_we;
  // Zihpm: retired-branch-taken flag threaded EX->MEM->WB
  logic            exmem_br_taken, memwb_br_taken;

`ifdef RISCV_FORMAL
  // RVFI payload threaded EX->MEM->WB (describes the instruction retiring in WB)
  logic [4:0]  exmem_rs1, exmem_rs2, memwb_rs1, memwb_rs2;
  logic [31:0] exmem_rs1v, exmem_rs2v, memwb_rs1v, memwb_rs2v;
  logic [31:0] exmem_pcw, memwb_pcw, exmem_memaddr, memwb_memaddr;
  logic        exmem_trap, exmem_entry, memwb_trap, memwb_entry;
  logic        irq_first, exmem_first, memwb_first;   // first instruction of an interrupt handler
  logic        memwb_memre, memwb_memwe;
  logic [3:0]  memwb_wmask;
  logic [1:0]  memwb_mw;
  logic [31:0] memwb_wdata, memwb_rdata;
  logic [63:0] rvfi_order_r;
  logic        rvfi_intr_r;
  // instruction as fetched (compressed: 16 bits, zero-extended) and its privilege
  logic [31:0] ifid_raw, idex_raw, exmem_raw, memwb_raw;
  logic [1:0]  exmem_mode, memwb_mode;
  logic        memwb_amo_wr;
  logic        idex_u2, exmem_u2, memwb_u2;   // rs2 is really read (same test as the hazard logic)
`endif

  // ==========================================================================
  // Control: stalls & redirects
  // ==========================================================================
  // registered EX redirect (applied one cycle after the branch leaves EX)
  logic            rdr_q;
  logic [XLEN-1:0] rdr_tgt_q;
  logic [XLEN-1:0] fwd_rs1, fwd_rs2;  // forwarded EX operands
  logic            pmp_stall;         // second PMP lookup (SECURE)
  logic            redirect;
  logic [XLEN-1:0] redirect_target;
  logic            load_use_stall;
  // branch-predictor update (driven from EX; consumed by the predictor always_ff)
  logic                bp_upd_en;      // a branch/jal is resolving in EX
  logic                bp_upd_cond;    // it is a conditional branch (updates BHT)
  logic                bp_upd_taken;   // actual outcome (taken)
  logic [XLEN-1:0]     bp_upd_pc;      // the branch PC
  logic [XLEN-1:0]     bp_upd_target;  // the actual taken target
  logic                bp_upd_isjal;   // unconditional (JAL) — always taken in BTB
  logic [GHR_BITS-1:0] bp_upd_ghist;   // GHR snapshot used for the prediction
  logic            md_stall;
  logic            mem_beat_stall;   // MEM is doing the 1st of two misaligned beats
  logic [1:0]      mbeat;            // MEM-stage beat of a multi-beat access
  logic [31:0]     ld_w0;            // captured first word of a misaligned load

  // Front-end stalls whenever EX/MEM cannot accept a new instruction.
  wire             fe_stall = load_use_stall | md_stall | mem_beat_stall;
  // EX-stage side effects (redirect, csr write, trap, mret, irq) are suppressed
  // while EX is frozen — by a muldiv OR a misaligned-memory 2nd beat downstream.
  wire             ex_freeze = md_stall | mem_beat_stall;

  // ---- RISC-V external debug (drain-to-halt on this 5-stage pipeline) -------
  logic            dbg_mode;        // halted in debug mode
  logic            halt_req;        // halt requested; fetch frozen, pipe draining
  logic            step_active;     // resumed with step; halt after one fetch
  logic [XLEN-1:0] dpc, dscratch0;
  logic            dcsr_ebreakm, dcsr_step;
  logic [2:0]      dcsr_cause;
  logic            dbg_ar_busy, dpc_cap_valid;
  logic            dbg_ebrk_cause;   // captured cause: 1=ebreak else 0=trigger
  logic [XLEN-1:0] dpc_cap;
  assign dbg_halted = dbg_mode;
  wire irq_now;                      // the instruction in EX gives way to an interrupt (assigned below)
  wire ebreak_to_debug = idex_valid && !rdr_q && !ex_freeze && !irq_now && idex_is_ebreak && dcsr_ebreakm && !dbg_mode && !trig_exec; // in EX
  wire step_halt_now = step_active && ifid_valid && !dbg_mode;   // one instr now in ID
  // trig_to_debug / trig_to_exc: hardware triggers in EX.
  // Declared as nets here and assigned near the trigger instance below.
  wire trig_to_debug;
  wire trig_x_dbg;
  wire trig_exec, trig_exec_dbg, trig_ldst, trig_ldst_dbg;
  // any reason to squash the EX instruction and drain into debug entry.
  wire to_debug_now = ebreak_to_debug | trig_to_debug;
  wire dbg_freeze = dbg_mode | halt_req | (dbg_haltreq & ~dbg_mode) |
                    step_halt_now;   // (to_debug_now flushes through rdr_q, then halt_req holds)
  wire dbg_resume_now = dbg_mode & dbg_resumereq;
  wire pipe_drained = !ifid_valid && !idex_valid && !exmem_valid && !memwb_valid && !rdr_q;
  wire        dbg_do     = dbg_mode && dbg_ar_valid && !dbg_ar_busy;
  wire        dbg_gpr_we = dbg_do && dbg_ar_write && !dbg_ar_csr;
  wire        dbg_csr_local = (dbg_ar_regno==12'h7b0)||(dbg_ar_regno==12'h7b1)||(dbg_ar_regno==12'h7b2);
  wire        dbg_csr_we = dbg_do && dbg_ar_write && dbg_ar_csr && !dbg_csr_local;
  wire [XLEN-1:0] dcsr_val = {4'd4, 12'd0, dcsr_ebreakm, 6'd0,
                              dcsr_cause, 3'd0, dcsr_step, 2'b11};

  // ==========================================================================
  // Memory interface: SYNCHRONOUS READ (block RAM, SRAM macro, AHB-style).
  //   imem_addr is the address of the NEXT fetch; imem_rdata returns it one
  //   clock later. dmem_* is driven from EX; dmem_rdata is sampled in MEM.
  //   Nothing is clocked on the falling edge, so every path has a full period.
  //
  // Branch prediction. The next-fetch address depends only on registers (PC,
  // BTB, BHT, RAS) and on two "is it compressed" bit-pairs of the fetched word:
  //   IF : BTB hit -> jump / return / branch with BHT taken steers the fetch
  //   ID : JAL, return or BHT-taken branch the BTB missed redirects (1 bubble)
  //   EX : everything is checked; a misprediction costs 3 bubbles
  // ==========================================================================
  localparam int unsigned BHT_ENTRIES = (1 << BHT_BITS);
  localparam int unsigned BTB_ENTRIES = (1 << BTB_BITS);
  localparam int unsigned BTB_TAGW     = XLEN - BTB_BITS - 1;
  // BTB set index: word address, with pc[1] folded into the top bit, so that code made of
  // 4-byte instructions uses every entry. Index and tag together hold all of pc[31:1].
  function automatic logic [BTB_BITS-1:0] btb_idx(input logic [XLEN-1:0] a);
    btb_idx = a[BTB_BITS+1:2] ^ {a[1], {(BTB_BITS-1){1'b0}}};
  endfunction
  function automatic logic [BTB_TAGW-1:0] btb_tagf(input logic [XLEN-1:0] a);
    btb_tagf = {a[XLEN-1:BTB_BITS+2], a[1]};
  endfunction
  localparam logic [1:0] BT_BRANCH = 2'd0, BT_JUMP = 2'd1, BT_RET = 2'd2;

  (* ram_style = "distributed" *) logic [1:0]          bht [0:BHT_ENTRIES-1];
  logic [BTB_ENTRIES-1:0]                               btb_valid;
  (* ram_style = "distributed" *) logic [BTB_TAGW-1:0] btb_tag [0:BTB_ENTRIES-1];
  (* ram_style = "distributed" *) logic [XLEN-1:1]     btb_tgt [0:BTB_ENTRIES-1];
  (* ram_style = "distributed" *) logic [1:0]          btb_typ [0:BTB_ENTRIES-1];
  logic [GHR_BITS-1:0]  ghist;                    // global history register

  logic [XLEN-1:0]      pc;        // PC of the instruction whose word is on imem_rdata
  logic [XLEN-1:2]      faddr;     // word address that produced imem_rdata
  logic [1:0]           ifid_ctr;  // BHT counter read with the instruction


  // Indexing is halfword-granular (pc[1] included): with RVC, a branch can sit
  // on a 2-byte boundary next to a non-branch in the same word.
  wire [BHT_BITS-1:0] bht_rd_idx = pc[BHT_BITS:1] ^ BHT_BITS'(ghist);
  wire [BTB_BITS-1:0] btb_rd_idx = btb_idx(pc);
  wire [1:0]          bht_rd     = bht[bht_rd_idx];
  wire [1:0]          btb_rd_typ = btb_typ[btb_rd_idx];
  wire                btb_hit    = BPRED && btb_valid[btb_rd_idx] &&
                                   (btb_tag[btb_rd_idx] == btb_tagf(pc));

  // ---- Return address stack: pushed/popped by ID, read by IF and ID ---------
  // Not check-pointed: a stale entry costs a misprediction, never correctness.
  localparam int unsigned RAS_N = 8, RAS_PW = 3;
  logic [XLEN-1:1]   ras [0:RAS_N-1];
  logic [RAS_PW-1:0] ras_ptr;          // next free slot
  logic [XLEN-1:1]   ras_top;          // registered copy of the top entry
  logic              ras_valid;
  logic [RAS_PW:0]   ras_cnt;

  wire             if_pred_taken  = btb_hit && ((btb_rd_typ == BT_JUMP) ||
                                                (btb_rd_typ == BT_RET && ras_valid) ||
                                                (btb_rd_typ == BT_BRANCH && bht_rd[1]));
  wire [XLEN-1:0]  if_pred_target = {(btb_rd_typ == BT_RET) ? ras_top : btb_tgt[btb_rd_idx], 1'b0};

  // ---- fetched word -> instruction -------------------------------------------
  wire [15:0] fetch_half = pc[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  wire [31:0] c_instr32;
  wire        c_is_comp, c_illegal;
  five_sipp_esr_rvc u_rvc (.instr16(fetch_half), .instr32(c_instr32),
                     .is_compressed(c_is_comp), .decomp_illegal(c_illegal));
  wire        lo_comp = (imem_rdata[1:0]   != 2'b11);
  wire        hi_comp = (imem_rdata[17:16] != 2'b11);
  // 32-bit instruction in the upper half whose low half is not saved yet
  wire        need_straddle = pc[1] && !straddle && !hi_comp;
  wire        is_comp_f     = !straddle && (pc[1] ? hi_comp : lo_comp);
  wire [31:0] fetched_instr = straddle  ? {imem_rdata[15:0], strad_lo}
                            : is_comp_f ? (c_illegal ? 32'h0 : c_instr32)
                            : imem_rdata;
  wire [2:0]  fetched_len   = is_comp_f ? 3'd2 : 3'd4;

  // Sequential flow. The next instruction starts in the upper half of the word
  // just read when (pc[1]==0 and it is compressed) or when finishing a straddle.
  // If that upper half is compressed it needs the same word again; otherwise it
  // is saved and the following word is fetched (no lost cycle).
  wire        next_in_hi = straddle || (!pc[1] && lo_comp);
  wire        seq_strad  = next_in_hi && !hi_comp;
  wire        seq_same   = next_in_hi &&  hi_comp;
  wire [XLEN-1:2] faddr_p1 = faddr + 30'd1;
  wire [XLEN-1:0] pc_p2 = pc + 32'd2;
  wire [XLEN-1:0] pc_p4 = pc + 32'd4;

  // ID-stage redirect for control flow the BTB did not know (assigned in ID)
  wire             id_redir;        // redirect taken this cycle
  wire             id_redir_sel;    // same without the stall terms (steers the address)
  wire [XLEN-1:0]  id_redir_tgt;

  wire             if_hold = dbg_freeze | fe_stall;
  wire             if_steer = if_pred_taken && !need_straddle;

  // next fetch word address
  logic [XLEN-1:2] faddr_n;
  always_comb begin
    if      (rdr_q)          faddr_n = rdr_tgt_q[XLEN-1:2];
    else if (dbg_resume_now) faddr_n = dpc[XLEN-1:2];
    else if (id_redir_sel)   faddr_n = id_redir_tgt[XLEN-1:2];
    else if (if_steer)       faddr_n = if_pred_target[XLEN-1:2];
    else if (seq_same)       faddr_n = faddr;
    else                     faddr_n = faddr_p1;
  end
  // While the front end holds, the memory is not clocked and keeps its output, so the
  // stall logic never enters the address path.
  assign imem_addr = rst ? RESET_PC : {faddr_n, 2'b00};
  assign imem_en   = rst | rdr_q | dbg_resume_now | !if_hold;

  always_ff @(posedge clk) begin
    if (rst) begin
      pc <= RESET_PC; faddr <= RESET_PC[XLEN-1:2];
      ifid_valid <= 1'b0; ifid_pc <= '0; ifid_instr <= '0;
      ifid_len <= 3'd4; straddle <= 1'b0; strad_lo <= 16'h0; ifid_ctr <= 2'b01;
      ifid_pred_taken <= 1'b0; ifid_pred_target <= '0; ifid_ghist <= '0;
    end else begin
      if (imem_en) faddr <= faddr_n;
      if (rdr_q) begin
        pc <= rdr_tgt_q; ifid_valid <= 1'b0; straddle <= 1'b0;
      end else if (dbg_resume_now) begin
        pc <= dpc; ifid_valid <= 1'b0; straddle <= 1'b0;       // resume: refetch at dpc
      end else if (dbg_freeze) begin
        // Halting/halted: stop fetching (pc holds). An instruction already in ID is not
        // refetched, so it must be allowed to finish: keep it while it waits on a stall.
        if (!fe_stall) ifid_valid <= 1'b0;
      end else if (fe_stall) begin
        // hold: keep pc, IF/ID and straddle state
      end else if (id_redir) begin
        pc <= id_redir_tgt; ifid_valid <= 1'b0; straddle <= 1'b0;
      end else if (need_straddle) begin
        strad_lo <= imem_rdata[31:16]; straddle <= 1'b1; ifid_valid <= 1'b0;
      end else begin
        ifid_valid       <= 1'b1;
        ifid_pc          <= pc;
        ifid_instr       <= fetched_instr;
`ifdef RISCV_FORMAL
        ifid_raw         <= is_comp_f ? {16'b0, fetch_half} : fetched_instr;
`endif
        ifid_len         <= fetched_len;
        ifid_pred_taken  <= if_pred_taken;
        ifid_pred_target <= if_pred_target;
        ifid_ghist       <= ghist;
        ifid_ctr         <= bht_rd;
        straddle         <= seq_strad && !if_pred_taken;
        strad_lo         <= imem_rdata[31:16];
        pc               <= if_pred_taken ? if_pred_target : is_comp_f ? pc_p2 : pc_p4;
      end
    end
  end


  // ==========================================================================
  // ID stage — decode + register read
  // ==========================================================================
  wire [6:0]  opcode = ifid_instr[6:0];
  wire [2:0]  funct3 = ifid_instr[14:12];
  wire [4:0]  rs1    = ifid_instr[19:15];
  wire [4:0]  rs2    = ifid_instr[24:20];
  wire [4:0]  rd     = ifid_instr[11:7];

  // immediate generator (shared leaf cell)
  logic [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j, id_imm;
  five_sipp_esr_immgen u_imm (.instr(ifid_instr),
    .imm_i(imm_i), .imm_s(imm_s), .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j));

  wire [11:0] sys_imm12 = ifid_instr[31:20];

  // regfile read
  logic [XLEN-1:0] rf_rdata1, rf_rdata2;
  logic            rf_we;
  logic [4:0]      rf_wa;
  logic [XLEN-1:0] rf_wd;

  // debug GPR access steals the idle read/write ports while halted
  wire [4:0]      rf_ra1_eff = (dbg_mode && dbg_ar_valid && !dbg_ar_csr)
                               ? dbg_ar_regno[4:0] : rs1;
  wire            rf_we_dbg  = dbg_gpr_we | rf_we;
  wire [4:0]      rf_wa_dbg  = dbg_gpr_we ? dbg_ar_regno[4:0] : rf_wa;
  wire [XLEN-1:0] rf_wd_dbg  = dbg_gpr_we ? dbg_ar_wdata      : rf_wd;
  five_sipp_esr_regfile u_rf (
    .clk(clk), .ra1(rf_ra1_eff), .ra2(rs2),
    .rd1(rf_rdata1), .rd2(rf_rdata2),
    .we(rf_we_dbg), .wa(rf_wa_dbg), .wd(rf_wd_dbg)
  );

  // ---- decoded control (combinational) ------------------------------------
  alu_op_e   d_alu_op;
  br_op_e    d_br_op;
  md_op_e    d_md_op;
  wb_sel_e   d_wb_sel;
  logic      d_use_pc, d_use_imm;
  logic      d_reg_we, d_mem_re, d_mem_we;
  logic [1:0] d_mem_width;
  logic      d_mem_unsigned;
  logic      d_is_branch, d_is_jal, d_is_jalr, d_is_md, d_is_csr;
  logic      d_is_ecall, d_is_ebreak, d_is_mret, d_illegal;
  logic      d_uses_rs2;

  five_sipp_esr_decode u_dec (
    .instr(ifid_instr), .imm_i(imm_i), .imm_s(imm_s), .imm_b(imm_b),
    .imm_u(imm_u), .imm_j(imm_j),
    .alu_op(d_alu_op), .br_op(d_br_op), .md_op(d_md_op), .wb_sel(d_wb_sel),
    .use_pc(d_use_pc), .use_imm(d_use_imm), .reg_we(d_reg_we),
    .mem_re(d_mem_re), .mem_we(d_mem_we), .mem_unsigned(d_mem_unsigned),
    .mem_width(d_mem_width), .is_branch(d_is_branch), .is_jal(d_is_jal),
    .is_jalr(d_is_jalr), .is_md(d_is_md), .is_csr(d_is_csr),
    .is_ecall(d_is_ecall), .is_ebreak(d_is_ebreak), .is_mret(d_is_mret),
    .illegal(d_illegal), .uses_rs2(d_uses_rs2), .id_imm(id_imm)
  );

  // ---- RV32 'A' (atomics) inline decode (five_sipp_esr_decode left untouched) -----
  // AMO opcode 0101111, funct3=010 (word). funct5 = instr[31:27] selects the op;
  // LR needs rs2==0. The address is rs1 (no immediate). rd gets the old memory.
  wire        is_amo     = (opcode==7'b0101111) && (funct3==3'b010);
  wire [4:0]  amo_f5     = ifid_instr[31:27];
  wire        is_lr      = is_amo && (amo_f5==5'b00010);   // LR.W
  wire        is_sc      = is_amo && (amo_f5==5'b00011);   // SC.W
  wire        is_amo_rmw = is_amo && !is_lr && !is_sc;      // AMO<op>.W
  wire        amo_valid  = is_amo &&
      ((amo_f5==5'b00010 && rs2==5'd0) ||                   // LR.W (rs2 must be 0)
       (amo_f5==5'b00011) || (amo_f5==5'b00001) ||          // SC / SWAP
       (amo_f5==5'b00000) || (amo_f5==5'b00100) ||          // ADD / XOR
       (amo_f5==5'b01100) || (amo_f5==5'b01000) ||          // AND / OR
       (amo_f5==5'b10000) || (amo_f5==5'b10100) ||          // MIN / MAX
       (amo_f5==5'b11000) || (amo_f5==5'b11100));           // MINU / MAXU
  // ---- RV32 'N' (user-level trap) URET, inline (five_sipp_esr_decode untouched) ----
  // URET = 0x00200073 (funct12=0x002, funct3=0). The shared decoder flags it
  // illegal (it only knows MRET); when SECURE the local N overlay in EX owns it,
  // so it must NOT be flagged illegal here. Non-SECURE => stays illegal.
  wire        is_uret_id  = USERTRAPS && (ifid_instr == 32'h00200073);
  // a valid AMO (or, when SECURE, a URET) is not illegal even though the shared
  // base decoder flags it so.
  wire        illegal_eff = d_illegal && !amo_valid && !is_uret_id;

  // ---- load-use hazard ----------------------------------------------------
  // The instruction in EX is a load; the instruction in ID needs its result.
  wire id_needs_rs1 = (opcode != OP_LUI) && (opcode != OP_AUIPC) &&
                      (opcode != OP_JAL);
  // An AMO/LR/SC produces its rd only in MEM (like a load), so a dependent must
  // stall one cycle to forward from MEM/WB instead of the stale EX/MEM result.
  // MUL is pipelined EX->MEM, so its result is available exactly like a load's.
  assign load_use_stall = idex_valid && (idex_mem_re || idex_is_amo || idex_is_mul || idex_is_late) &&
                          (idex_rd != 5'd0) && ifid_valid &&
                          (((idex_rd == rs1) && id_needs_rs1) ||
                           ((idex_rd == rs2) && (d_uses_rs2 || is_amo)));

  // ==========================================================================
  // ID/EX register
  // ==========================================================================
  // A bubble is inserted on redirect, load-use stall, or when front-end
  // stalls for muldiv (EX holds, so feed a bubble downstream is handled in EX).
  // rdr_q: the instruction in ID (and the one in EX) is on the wrong path.
  wire id_bubble = rdr_q | load_use_stall;

  // ---- ID-stage control flow: PC-relative targets, late prediction, RAS ------
  wire [XLEN-1:0] id_br_target = ifid_pc + (d_is_jal ? imm_j : imm_b);
  wire [XLEN-1:0] id_seq_next  = ifid_pc + {29'd0, ifid_len};
  wire id_rd_link  = (rd  == 5'd1) || (rd  == 5'd5);
  wire id_rs1_link = (rs1 == 5'd1) || (rs1 == 5'd5);
  wire id_is_ret   = d_is_jalr && id_rs1_link && !id_rd_link;
  wire id_is_call  = (d_is_jal || d_is_jalr) && id_rd_link;
  wire id_go       = ifid_valid && !rdr_q && !fe_stall && !dbg_freeze;  // leaves ID now
  assign id_redir     = id_go && id_redir_sel;
  assign id_redir_sel = BPRED && ifid_valid && !ifid_pred_taken &&
                        (d_is_jal || (d_is_branch && ifid_ctr[1]) || (id_is_ret && ras_valid));
  assign id_redir_tgt = d_is_jalr ? {ras_top, 1'b0} : id_br_target;

  wire [RAS_PW-1:0] ras_ptr_m2 = ras_ptr - 3'd2;
  always_ff @(posedge clk) begin
    if (rst) begin
      ras_ptr <= '0; ras_cnt <= '0; ras_valid <= 1'b0; ras_top <= '0;
    end else if (BPRED && id_go) begin
      if (id_is_call) begin
        ras[ras_ptr] <= id_seq_next[XLEN-1:1];
        ras_top      <= id_seq_next[XLEN-1:1];
        ras_ptr      <= ras_ptr + 1'b1;
        ras_valid    <= 1'b1;
        if (ras_cnt != RAS_N) ras_cnt <= ras_cnt + 1'b1;
      end else if (id_is_ret && ras_valid) begin
        ras_top   <= ras[ras_ptr_m2];
        ras_ptr   <= ras_ptr - 1'b1;
        ras_cnt   <= ras_cnt - 1'b1;
        ras_valid <= (ras_cnt > 1);
      end
    end
  end

  // ---- CSR address check (decided in ID) -------------------------------------
  // An access to a CSR this core does not have is an illegal instruction. Registers the
  // privileged spec requires but which have no function here read 0 (mstatush, mimpid,
  // mconfigptr, mhpmcounter/mhpmevent 7..31; with U-mode mcounteren, menvcfg, mseccfgh).
  // dcsr/dpc/dscratch exist in Debug Mode only, which does not execute instructions.
  function automatic logic csr_exists(input logic [11:0] a);
    casez (a)      // first match wins (the ranges below include some of these)
      12'h300, 12'h301, 12'h304, 12'h305, 12'h310,                       // mstatus misa mie mtvec mstatush
      12'h340, 12'h341, 12'h342, 12'h343, 12'h344,                       // mscratch mepc mcause mtval mip
      12'hB00, 12'hB02, 12'hB80, 12'hB82,                                // mcycle(h) minstret(h)
      12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15,                       // identification
      12'h7A0, 12'h7A1, 12'h7A2, 12'h7A4:    csr_exists = 1'b1;          // triggers
      12'b1011_?00?_????:                    csr_exists = (a[4:0] >= 5'd3);   // mhpmcounter(h) 3..31
      12'b0011_001?_????:                    csr_exists = (a[4:0] >= 5'd3);   // mhpmevent 3..31
      12'h302, 12'h000, 12'h004, 12'h005,                                // medeleg, user-trap CSRs
      12'h040, 12'h041, 12'h042, 12'h043, 12'h044: csr_exists = USERTRAPS;
      12'h306, 12'h30A, 12'h31A, 12'h747, 12'h757,                       // mcounteren menvcfg(h) mseccfg(h)
      12'b0011_1010_00??, 12'b0011_1011_????: csr_exists = SECURE;       // pmpcfg0..3, pmpaddr0..15
      default:                               csr_exists = 1'b0;
    endcase
  endfunction

  // ---- forwarding selects, decided in ID so EX starts from a registered mux ---
  // 01: producer is in EX now (its result is in EX/MEM next cycle)
  // 10: producer is in MEM now (its result is in MEM/WB next cycle)
  function automatic logic [1:0] fwd_sel(input logic [4:0] r);
    if      (idex_valid  && idex_reg_we  && (idex_rd  != 5'd0) && (idex_rd  == r)) fwd_sel = 2'b01;
    else if (exmem_valid && exmem_reg_we && (exmem_rd != 5'd0) && (exmem_rd == r)) fwd_sel = 2'b10;
    else                                                                           fwd_sel = 2'b00;
  endfunction
  logic [1:0] idex_fsel1, idex_fsel2;

  always_ff @(posedge clk) begin
    if (rst) begin
      idex_valid <= 1'b0;
    end else if (rdr_q) begin
      idex_valid <= 1'b0;              // squash the wrong path
    end else if (md_stall || mem_beat_stall) begin
      // hold ID/EX while a divide runs or MEM needs the bus. The producers move
      // on, so keep the operand values that are being forwarded right now.
      idex_rdata1 <= fwd_rs1; idex_fsel1 <= 2'b00;
      idex_rdata2 <= fwd_rs2; idex_fsel2 <= 2'b00;
    end else if (id_bubble || !ifid_valid) begin
      idex_valid <= 1'b0;
    end else begin
      idex_valid        <= 1'b1;
      idex_pc           <= ifid_pc;
      idex_pred_taken   <= ifid_pred_taken | id_redir;
      idex_pred_target  <= id_redir ? id_redir_tgt : ifid_pred_target;
      idex_ctr          <= ifid_ctr;
      idex_comp         <= (ifid_len == 3'd2);
      idex_br_target    <= id_br_target;
      idex_seq_next     <= id_seq_next;
      idex_fsel1        <= fwd_sel(rs1);
      idex_fsel2        <= fwd_sel(rs2);
      idex_ghist        <= ifid_ghist;
      idex_instr        <= ifid_instr;
`ifdef RISCV_FORMAL
      idex_raw          <= ifid_raw;
      idex_u2           <= d_uses_rs2 || is_amo;
`endif
      idex_imm          <= amo_valid ? 32'd0 : id_imm;   // AMO address = rs1
      idex_rdata1       <= rf_rdata1;
      idex_rdata2       <= rf_rdata2;
      idex_rs1          <= rs1;
      idex_rs2          <= rs2;
      idex_rd           <= rd;
      idex_alu_op       <= d_alu_op;
      idex_br_op        <= d_br_op;
      idex_md_op        <= d_md_op;
      idex_wb_sel       <= d_wb_sel;
      idex_use_pc       <= d_use_pc;
      idex_use_imm      <= d_use_imm;
      idex_reg_we       <= d_reg_we || amo_valid;  // AMO/LR/SC all write rd
      idex_mem_re       <= d_mem_re;
      idex_mem_we       <= d_mem_we;
      idex_is_amo       <= amo_valid;
      idex_is_lr        <= is_lr;
      idex_is_sc        <= is_sc;
      idex_is_amo_rmw   <= is_amo_rmw;
      idex_amo_f5       <= amo_f5;
      idex_mem_width    <= d_mem_width;
      idex_mem_unsigned <= d_mem_unsigned;
      idex_is_branch    <= d_is_branch;
      idex_is_jal       <= d_is_jal;
      idex_is_jalr      <= d_is_jalr;
      idex_is_md        <= d_is_md && funct3[2];          // DIV/REM (iterative)
      idex_is_late      <= alu_is_late(d_alu_op) && (d_wb_sel == WB_ALU);   // result in MEM
      idex_is_mul       <= d_is_md && !funct3[2];         // MUL* (pipelined)
      idex_is_csr       <= d_is_csr;
      idex_csr_op       <= funct3;
      idex_csr_addr     <= sys_imm12;
      idex_csr_imm_mode <= funct3[2];
      idex_csr_uimm     <= rs1;
      idex_is_ecall     <= d_is_ecall;
      idex_is_ebreak    <= d_is_ebreak;
      idex_is_mret      <= d_is_mret;
      idex_illegal      <= illegal_eff || (d_is_csr && !csr_exists(sys_imm12));   // a valid AMO is not illegal
    end
  end

  // ==========================================================================
  // EX stage
  // ==========================================================================
  // Forwarding
  assign fwd_rs1 = idex_fsel1[0] ? exmem_result : idex_fsel1[1] ? memwb_result : idex_rdata1;
  assign fwd_rs2 = idex_fsel2[0] ? exmem_result : idex_fsel2[1] ? memwb_result : idex_rdata2;
  // EX holds a right-path instruction (rdr_q: a redirect left EX last cycle)
  wire            ex_v    = idex_valid && !rdr_q;

  // ALU
  logic [XLEN-1:0] alu_a, alu_b, alu_y;
  assign alu_a = idex_use_pc  ? idex_pc  : fwd_rs1;
  assign alu_b = idex_use_imm ? idex_imm : fwd_rs2;

  five_sipp_esr_alu u_alu (.op(idex_alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

  // Branch comparison (shared leaf cell), on the forwarded EX operands
  logic br_taken;
  five_sipp_esr_branch u_br (.br_op(idex_br_op), .a(fwd_rs1), .b(fwd_rs2), .taken(br_taken));

  // muldiv unit
  logic        md_done, md_busy;
  logic [XLEN-1:0] md_result;
  logic        md_inflight;     // a muldiv has been started for current EX instr

  five_sipp_esr_muldiv u_md (
    .clk(clk), .rst(rst),
    .start(ex_v && idex_is_md && !md_inflight && !md_busy && !pmp_stall && !irq_wait),
    .op(idex_md_op), .a(fwd_rs1), .b(fwd_rs2),
    .busy(md_busy), .done(md_done), .result(md_result)
  );

  // md_stall holds the front-end until the muldiv result is ready.
  // pmp_stall (SECURE only): second PMP lookup for an access or an instruction that
  // crosses a word boundary.
  // irq_wait: mstatus, mie or mtvec was written by the instruction before; irq_q is current
  // one cycle later.
  logic irq_csr_q;
  wire  irq_wait = ex_v && irq_csr_q;
  assign md_stall = (ex_v && idex_is_md && !md_done) || pmp_stall || irq_wait;

  always_ff @(posedge clk) begin
    if (rst)              md_inflight <= 1'b0;
    else if (md_done)     md_inflight <= 1'b0;
    else if (ex_v && idex_is_md && !md_busy && !md_inflight && !pmp_stall && !irq_wait)
                          md_inflight <= 1'b1;
  end

  // CSR
  wire  [11:0]     csr_raddr  = idex_csr_addr;
  wire  [XLEN-1:0] csr_file_rdata;         // read data from the shared five_sipp_esr_csr
  wire  [XLEN-1:0] trig_csr_rdata;         // read data from the local trigger unit
  logic [XLEN-1:0] csr_rdata;              // muxed: trigger CSRs override the file
  // trigger CSRs are core-local (kept OUT of the five_sipp_esr_csr leaf
  // cell): 0x7A0..0x7A2, 0x7A4.
  wire  [11:0]     csr_addr_q = dbg_mode ? dbg_ar_regno : csr_raddr;
  wire             is_trig_csr = (csr_addr_q==12'h7A0)||(csr_addr_q==12'h7A1)||
                                 (csr_addr_q==12'h7A2)||(csr_addr_q==12'h7A4);
  wire  [XLEN-1:0] csr_src    = idex_csr_imm_mode ? {27'b0, idex_csr_uimm}
                                                  : fwd_rs1;
  logic [XLEN-1:0] csr_wval;
  logic            csr_we;
  wire  [1:0]      csr_fn = idex_csr_op[1:0];
  always_comb begin
    unique case (csr_fn)
      2'b01:  csr_wval = csr_src;                 // CSRRW(I)
      2'b10:  csr_wval = csr_rdata |  csr_src;    // CSRRS(I)
      2'b11:  csr_wval = csr_rdata & ~csr_src;    // CSRRC(I)
      default: csr_wval = csr_rdata;
    endcase
    // CSRRS/C with rs1/uimm == 0 must not write.
    csr_we = ex_v && idex_is_csr &&
             !((csr_fn != 2'b01) &&
               (idex_csr_imm_mode ? (idex_csr_uimm == 5'd0)
                                  : (idex_rs1 == 5'd0)));
  end

  // ==========================================================================
  // SECURE overlay (Block A): M/U privilege + PMP + N-user-trap state.
  // ==========================================================================
  // SECURE-only. The shared five_sipp_esr_csr owns the priv/PMP architectural state
  // (U_MODE/PMP_REGIONS options); two combinational five_sipp_esr_pmp checkers validate
  // the fetch address (idex_pc) and the load/store address (alu_y) — both known
  // here in EX, exactly where every other synchronous trap resolves. Default
  // (SECURE=0) ties everything off: priv stays M, no PMP logic, byte-identical.
  localparam int NPMP = 8;
  wire [1:0]   cur_priv;                 // 11=M, 00=U (from the shared CSR)
  wire         fetch_m, data_m, mmwp_w;  // fetch/data priv is M; mseccfg.MMWP
  wire         mml_w;                    // mseccfg.MML (Smepmp machine mode lockdown)
  wire [127:0] pmpcfg_w;
  wire [511:0] pmpaddr_w;
  wire acc_fetch_fault, acc_load_fault, acc_store_fault;
  wire [XLEN-1:0] fault_pc, fault_addr;
  // Privileged-operation faults from U-mode (all illegal-instruction traps):
  //  - access to a CSR above User level (address bits [9:8] != 00: Supervisor,
  //    Hypervisor or Machine)
  //  - MRET (a trap-return; only legal in M-mode)
  // Checked here (not in the shared decode/CSR leaf cells) so they stay untouched.
  wire priv_low        = SECURE && (cur_priv != 2'b11);
  wire csr_priv_fault  = priv_low && idex_is_csr && (idex_csr_addr[9:8] != 2'b00);
  wire mret_priv_fault = priv_low && idex_is_mret;
  //  - WFI when mstatus.TW is set
  wire mstatus_tw;
  wire wfi_priv_fault  = priv_low && mstatus_tw && (idex_instr == 32'h10500073);
  wire priv_fault      = csr_priv_fault | mret_priv_fault | wfi_priv_fault;
  // RV32 'N' URET recognised in EX (the shared decoder doesn't know it).
  wire is_uret         = USERTRAPS && (idex_instr == 32'h00200073);

  // Data-access view for the PMP check. Atomics (A) access memory too: LR.W is
  // checked as a load, SC.W and AMO<op>.W as stores (a store/AMO access fault,
  // cause 7). Their address is rs1 (no offset), not the ALU sum.
  wire            ls_rd   = idex_mem_re || (idex_is_amo && idex_is_lr);
  wire            ls_wr   = idex_mem_we || (idex_is_amo && !idex_is_lr);
  wire [XLEN-1:0] ls_addr = fwd_rs1 + idex_imm;   // dedicated adder (imm = 0 for AMO)

  generate if (SECURE) begin : g_pmp
    wire pmp_fetch_fault, pmp_data_fault;
    // Every byte must be permitted. PMP granularity is 4 bytes, so an access inside
    // one word needs one lookup; one that spans two words is looked up twice.
    wire [2:0] ls_last  = {1'b0, ls_addr[1:0]} + ((idex_mem_width == 2'd2) ? 3'd3 :
                                                  (idex_mem_width == 2'd1) ? 3'd1 : 3'd0);
    wire       ls_span  = (idex_mem_re || idex_mem_we) && ls_last[2];
    wire       if_span  = idex_pc[1] && !idex_comp;
    logic      pmp_b2, ff_q, df_q, ls_span_q;               // second lookup, result of the first
    logic [XLEN-1:2] ls_next, if_next;
    always_ff @(posedge clk) begin
      if (rst) pmp_b2 <= 1'b0;
      else     pmp_b2 <= pmp_stall ? 1'b1 : (ex_freeze && pmp_b2);
      if (pmp_stall) begin
        ff_q <= pmp_fetch_fault; df_q <= pmp_data_fault; ls_span_q <= ls_span;
        ls_next <= ls_span ? ls_addr[XLEN-1:2] + 30'd1 : ls_addr[XLEN-1:2];
        if_next <= if_span ? idex_pc[XLEN-1:2] + 30'd1 : idex_pc[XLEN-1:2];
      end
    end
    assign pmp_stall = ex_v && (ls_span || if_span) && !pmp_b2 && !mem_beat_stall;
    wire [XLEN-1:0] if_chk = pmp_b2 ? {if_next, 2'b00} : idex_pc;
    wire [XLEN-1:0] ls_chk = pmp_b2 ? {ls_next, 2'b00} : ls_addr;
    five_sipp_esr_pmp #(.NPMP(NPMP)) u_pmp_if (   // instruction-fetch check (idex_pc)
      .cfg(pmpcfg_w[8*NPMP-1:0]), .addrreg(pmpaddr_w[32*NPMP-1:0]),
      .addr(if_chk), .priv_m(fetch_m), .mmwp(mmwp_w), .mml(mml_w),
      .do_r(1'b0), .do_w(1'b0), .do_x(1'b1), .fault(pmp_fetch_fault)
    );
    five_sipp_esr_pmp #(.NPMP(NPMP)) u_pmp_ls (   // load/store/AMO check (data address)
      .cfg(pmpcfg_w[8*NPMP-1:0]), .addrreg(pmpaddr_w[32*NPMP-1:0]),
      .addr(ls_chk), .priv_m(data_m), .mmwp(mmwp_w), .mml(mml_w),
      .do_r(ls_rd), .do_w(ls_wr), .do_x(1'b0), .fault(pmp_data_fault)
    );
    assign fault_pc   = (pmp_b2 && !ff_q && if_span) ? {if_next, 2'b00} : idex_pc;
    assign fault_addr = (pmp_b2 && !df_q && ls_span_q) ? {ls_next, 2'b00} : ls_addr;
    assign acc_fetch_fault = ex_v && (pmp_fetch_fault || (pmp_b2 && ff_q));
    assign acc_load_fault  = ex_v && ls_rd && (pmp_data_fault || (pmp_b2 && df_q));
    assign acc_store_fault = ex_v && ls_wr && (pmp_data_fault || (pmp_b2 && df_q));
  end else begin : g_nopmp
    assign pmp_stall       = 1'b0;
    assign fault_pc        = idex_pc;
    assign fault_addr      = ls_addr;
    assign acc_fetch_fault = 1'b0;
    assign acc_load_fault  = 1'b0;
    assign acc_store_fault = 1'b0;
  end endgenerate
  wire acc_fault = acc_fetch_fault | acc_load_fault | acc_store_fault;

  // ---- N-extension architectural state (SECURE-only) -----------------------
  // The shared five_sipp_esr_csr models only M-mode; the N state + delegate-to-U
  // trap/return semantics live entirely here, layered over it. A delegated trap
  // keeps priv=U, so the shared CSR's M-mode trap machinery is simply suppressed
  // (deleg gates its trap_set). See Block B (write/trap/URET) near the CSR.

  localparam logic [11:0] CSR_USTATUS  = 12'h000;
  localparam logic [11:0] CSR_UIE      = 12'h004;
  localparam logic [11:0] CSR_UTVEC    = 12'h005;
  localparam logic [11:0] CSR_USCRATCH = 12'h040;
  localparam logic [11:0] CSR_UEPC     = 12'h041;
  localparam logic [11:0] CSR_UCAUSE   = 12'h042;
  localparam logic [11:0] CSR_UTVAL    = 12'h043;
  localparam logic [11:0] CSR_UIP      = 12'h044;
  localparam logic [11:0] CSR_MEDELEG  = 12'h302;

  logic [XLEN-1:0] utvec_r, uepc_r, ucause_r, utval_r, uscratch_r, medeleg_r;
  logic            ustatus_uie, ustatus_upie;   // ustatus.UIE (bit0), UPIE (bit4)
  // uie/uip modelled as storage only (no U-mode IRQ delivery in this embedded
  // core); they read/write-back so software sees architectural CSRs.
  logic [XLEN-1:0] uie_r, uip_r;

  // N user CSRs share the same address mux as the trigger/CSR file (csr_addr_q).
  wire is_ucsr = USERTRAPS &&
       ((csr_addr_q==CSR_USTATUS)||(csr_addr_q==CSR_UIE)||(csr_addr_q==CSR_UTVEC)||
        (csr_addr_q==CSR_USCRATCH)||(csr_addr_q==CSR_UEPC)||(csr_addr_q==CSR_UCAUSE)||
        (csr_addr_q==CSR_UTVAL)||(csr_addr_q==CSR_UIP)||(csr_addr_q==CSR_MEDELEG));
  logic [XLEN-1:0] ucsr_rdata;
  always_comb begin
    unique case (csr_addr_q)
      CSR_USTATUS : ucsr_rdata = {27'b0, ustatus_upie, 3'b0, ustatus_uie};
      CSR_UIE     : ucsr_rdata = uie_r;
      CSR_UTVEC   : ucsr_rdata = utvec_r;
      CSR_USCRATCH: ucsr_rdata = uscratch_r;
      CSR_UEPC    : ucsr_rdata = uepc_r;
      CSR_UCAUSE  : ucsr_rdata = ucause_r;
      CSR_UTVAL   : ucsr_rdata = utval_r;
      CSR_UIP     : ucsr_rdata = uip_r;
      CSR_MEDELEG : ucsr_rdata = medeleg_r;
      default     : ucsr_rdata = '0;
    endcase
  end

  // Architectural trap detection (EX). EBREAK enters debug (not a trap) when
  // dcsr.ebreakm set. Computed independently of triggers to break the
  // combinational loop (the trigger check keys off arch_trap, then ex_trap adds
  // trigger-caused breakpoint exceptions on top).
  // illegal now also covers SECURE U-mode privileged-op faults (M-CSR / MRET).
  // Writing a read-only CSR (address bits [11:10] == 11) is illegal in every
  // mode. CSRRW(I) always writes; CSRRS/CSRRC(I) write unless rs1/uimm is 0.
  wire         csr_wr_try  = idex_is_csr &&
                             !((csr_fn != 2'b01) &&
                               (idex_csr_imm_mode ? (idex_csr_uimm == 5'd0)
                                                  : (idex_rs1 == 5'd0)));
  wire         csr_ro_fault = csr_wr_try && (idex_csr_addr[11:10] == 2'b11);
  wire         illegal_all = idex_illegal | priv_fault | csr_ro_fault;
  wire         amo_misaligned = idex_is_amo && (fwd_rs1[1:0] != 2'b00);
  logic        arch_trap;
  logic [3:0]  arch_cause;
  // Priority (RISC-V): instruction access-fault > illegal > ecall (priv-aware)
  // > breakpoint(ebreak) > load access-fault > store access-fault.
  always_comb begin
    arch_trap  = 1'b0;
    arch_cause = CAUSE_ILLEGAL;
    if (ex_v && !irq_now) begin
      if (acc_fetch_fault)      begin arch_trap = 1'b1; arch_cause = 4'd1;            end  // instr access-fault
      else if (illegal_all)     begin arch_trap = 1'b1; arch_cause = CAUSE_ILLEGAL;  end
      else if (idex_is_ecall)   begin arch_trap = 1'b1; arch_cause = (cur_priv==2'b00) ? 4'd8 : CAUSE_ECALL_M; end
      else if (idex_is_ebreak && !dcsr_ebreakm) begin arch_trap = 1'b1; arch_cause = CAUSE_BREAKPOINT; end
      else if (amo_misaligned)  begin arch_trap = 1'b1; arch_cause = idex_is_lr ? 4'd4 : 4'd6; end  // atomics must be aligned
      else if (acc_load_fault)  begin arch_trap = 1'b1; arch_cause = 4'd5;            end  // load access-fault
      else if (acc_store_fault) begin arch_trap = 1'b1; arch_cause = 4'd7;            end  // store access-fault
    end
  end
  // Hardware triggers, in the order of the privileged specification: an execute (address) trigger
  // comes before every exception of the instruction; a load/store address trigger comes after
  // fetch fault and illegal instruction (trig_ldst_ok) and before misaligned and access faults.
  wire         trig_x_exc  = trig_exec && !trig_exec_dbg;
  wire         ex_trap_e   = arch_trap || trig_exec;                     // early part: no side effect in EX
  wire         ex_trap     = arch_trap || trig_x_exc || (trig_ldst && !trig_ldst_dbg);
  wire [3:0]   ex_cause    = (trig_x_exc || trig_ldst) ? CAUSE_BREAKPOINT : arch_cause;
  // mtval/utval for the trap: fetch fault -> pc; load/store fault -> data addr;
  // illegal -> faulting instruction word; trigger -> trigger addr; else 0.
  // An access that spans two words reports the part that faulted.
  // Same order as ex_cause.
  wire [XLEN-1:0] ex_tval = trig_x_exc                     ? idex_pc    :
                            acc_fetch_fault                  ? fault_pc   :
                            illegal_all                      ? idex_instr :
                            idex_is_ecall                    ? 32'b0      :
                            (idex_is_ebreak && arch_trap)     ? idex_pc    :
                            (trig_ldst | amo_misaligned)     ? ls_addr    :
                            (acc_load_fault|acc_store_fault) ? fault_addr : 32'b0;

  // debug abstract CSR access steals the CSR file address/data while halted
  wire [11:0] csr_addr_eff = dbg_mode ? dbg_ar_regno : csr_raddr;
  // trigger + N user CSRs override the shared-file read (normal EX and via debug).
  assign csr_rdata = is_trig_csr ? trig_csr_rdata :
                     is_ucsr     ? ucsr_rdata     : csr_file_rdata;
  assign dbg_ar_rdata = !dbg_ar_csr           ? rf_rdata1 :  // GPR (rf_ra1 = regno)
                        (dbg_ar_regno==12'h7b0) ? dcsr_val :
                        (dbg_ar_regno==12'h7b1) ? dpc      :
                        (dbg_ar_regno==12'h7b2) ? dscratch0:
                        is_trig_csr             ? trig_csr_rdata :
                        is_ucsr                 ? ucsr_rdata :
                        csr_rdata;                            // CSR (addr = regno)

  logic [XLEN-1:0] mtvec_w, mtvec_irq_w, mepc_w;
  wire             irq_req;
  wire [3:0]       irq_cause;
  wire idex_is_fencei = (idex_instr[6:0] == OP_FENCE) && (idex_instr[14:12] == 3'b001);
  // An interrupt is taken in front of the instruction in EX: that instruction is dropped
  // before it has any effect, and mepc points at it. So it does not matter what it is, and an
  // interrupt that the previous instruction enabled (CSR write, MRET) is never late.
  // The decision, its cause and its target come from registers. They are up to date for every
  // instruction in EX: after a trap or MRET several bubbles pass, and irq_wait holds EX for one
  // cycle after a write to mstatus, mie or mtvec. While single-stepping, interrupts are off
  // (dcsr.stepie = 0). A halt request does not hide an interrupt: the hart then halts at the handler.
  logic            irq_q;
  logic [3:0]      irq_cause_q;
  logic [XLEN-1:0] irq_tgt_q;
  assign irq_now = irq_q && !step_active;
  wire take_irq  = ex_v && !ex_freeze && irq_now;

  // Trap entry is decided in EX and recorded one cycle later, in the cycle that
  // flushes the pipeline anyway (rdr_q), so the CSR file sees only registers.
  logic            tq_valid, tq_irq, tq_deleg;
  logic [3:0]      tq_cause;
  logic [XLEN-1:0] tq_epc, tq_tval;

  // ---- Zihpm event strobes: decoded from the instruction retiring in WB.
  // (minstret and the INSTRET event count at EX exit instead; see ex_retire.)
  wire [6:0] rwb_op    = memwb_instr[6:0];
  wire       ev_branch = memwb_valid && (rwb_op == OP_BRANCH);
  wire       ev_load   = memwb_valid && (rwb_op == OP_LOAD);
  wire       ev_store  = memwb_valid && (rwb_op == OP_STORE);
  wire       ev_brtaken= memwb_valid && (rwb_op == OP_BRANCH) && memwb_br_taken;

  // Effective CSR write in normal EX (used by both the shared file and the
  // trigger unit; the trigger unit takes the trigger addresses, the file takes
  // the rest — they are mutually exclusive via is_trig_csr).
  wire csr_we_eff = dbg_mode ? dbg_csr_we : (csr_we && !ex_trap_e && !ex_freeze && !irq_now);
  wire [XLEN-1:0] csr_wdata_eff = dbg_mode ? dbg_ar_wdata : csr_wval;
  always_ff @(posedge clk) begin
    irq_q       <= irq_req && !rst;
    irq_cause_q <= irq_cause;
    irq_tgt_q   <= mtvec_irq_w;
    irq_csr_q   <= !rst && csr_we_eff && !dbg_mode && (idex_csr_addr == CSR_MSTATUS ||
                   idex_csr_addr == CSR_MIE || idex_csr_addr == CSR_MTVEC);
  end

  // ---- SECURE overlay (Block B): delegate-to-U decision + effective writes ---
  // A synchronous exception taken in U-mode is delivered to U iff its cause bit
  // is set in medeleg. A delegated trap keeps priv=U, so the shared (M-mode) CSR
  // trap machinery is simply suppressed (deleg gates its trap_set). N user-CSR
  // writes are routed to the local N block (Block C) and kept off the shared CSR.
  wire deleg_trap = USERTRAPS && (cur_priv==2'b00) && ex_trap && !ex_freeze &&
                    medeleg_r[ex_cause];
  always_ff @(posedge clk) begin
    if (rst) tq_valid <= 1'b0;
    else     tq_valid <= (ex_trap && !ex_freeze && !to_debug_now) || take_irq;
    tq_irq   <= !ex_trap;
    tq_deleg <= deleg_trap;
    tq_cause <= ex_trap ? ex_cause : irq_cause_q;
    tq_epc   <= idex_pc;
    tq_tval  <= ex_trap ? ex_tval  : 32'b0;
  end
  // minstret counts an instruction when it leaves EX (every synchronous trap is
  // resolved in EX, so it is then certain to retire). Counting here rather than
  // in WB keeps a CSR write to minstret in program order: instructions older
  // than the write are already counted, so the next instruction reads exactly
  // the written value. A trapping instruction (ECALL/EBREAK/illegal/fault) does
  // not retire.
  // (registered: the CSR file adds a pending count when minstret is read)
  logic retire_q;
  wire  wr_minstret = csr_we_eff && !dbg_mode &&
                      (idex_csr_addr == CSR_MINSTRET || idex_csr_addr == CSR_MINSTRETH);
  always_ff @(posedge clk) retire_q <= !rst && ex_retire && !wr_minstret;
  wire ex_retire  = ex_v && !md_stall && !to_debug_now && !mem_beat_stall &&
                    !ex_trap && !irq_now;
  wire ucsr_we    = csr_we_eff && is_ucsr;

  five_sipp_esr_csr #(.MISA_VAL((32'b01<<30)|(1<<8)|(1<<12)|(1<<2)|(1<<1)|(1<<0)),  // RV32IMAC + Zbb (B)
                .U_MODE(SECURE), .PMP_REGIONS(SECURE ? NPMP : 0)) u_csr (  // secure opt
    .clk(clk), .rst(rst),
    .csr_addr(csr_addr_eff), .csr_rdata(csr_file_rdata),
    .csr_we(csr_we_eff && !is_trig_csr && !is_ucsr),
    .csr_wdata(csr_wdata_eff),
    // privilege + PMP outputs (meaningful only when SECURE)
    .priv_o(cur_priv), .fetch_m_o(fetch_m), .data_m_o(data_m), .mmwp_o(mmwp_w),
    .mml_o(mml_w),
    .pmpcfg_o(pmpcfg_w), .pmpaddr_o(pmpaddr_w),
    // delegated-to-U exceptions are handled by the local N block, not the M CSR
    .trap_set(tq_valid && !tq_deleg),
    .trap_cause(tq_cause),
    .trap_interrupt(tq_irq),
    .trap_epc(tq_epc),
    .trap_tval(tq_tval),
    .mret(ex_v && idex_is_mret && !mret_priv_fault && !acc_fetch_fault && !trig_exec && !ex_freeze && !irq_now),
    .retire(retire_q),
    .ev_branch(ev_branch), .ev_brtaken(ev_brtaken),
    .ev_load(ev_load), .ev_store(ev_store),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext),
    .irq_req(irq_req), .irq_cause(irq_cause),
    .tw_o(mstatus_tw), .mtvec_o(mtvec_w), .mtvec_irq_o(mtvec_irq_w), .mepc_o(mepc_w)
  );

  // ---- SECURE overlay (Block C): N architectural state write/trap/URET -------
  generate if (USERTRAPS) begin : g_ntrap
    always_ff @(posedge clk) begin
      if (rst) begin
        utvec_r<='0; uepc_r<='0; ucause_r<='0; utval_r<='0; uscratch_r<='0;
        medeleg_r<='0; uie_r<='0; uip_r<='0; ustatus_uie<=1'b0; ustatus_upie<=1'b0;
      end else begin
        // priority: a delegated trap / URET this cycle over a software CSR write.
        if (tq_valid && tq_deleg) begin
          uepc_r       <= tq_epc;
          ucause_r     <= {28'b0, tq_cause};
          utval_r      <= tq_tval;
          ustatus_upie <= ustatus_uie;   // save UIE
          ustatus_uie  <= 1'b0;          // disable U interrupts in handler
        end else if (ex_v && is_uret && !acc_fetch_fault && !trig_exec && !ex_freeze && !irq_now) begin
          ustatus_uie  <= ustatus_upie;  // restore UIE
          ustatus_upie <= 1'b1;
        end else if (ucsr_we) begin
          unique case (csr_addr_q)
            CSR_USTATUS : begin ustatus_uie<=csr_wdata_eff[0]; ustatus_upie<=csr_wdata_eff[4]; end
            CSR_UIE     : uie_r      <= csr_wdata_eff;
            CSR_UTVEC   : utvec_r    <= csr_wdata_eff;
            CSR_USCRATCH: uscratch_r <= csr_wdata_eff;
            CSR_UEPC    : uepc_r     <= csr_wdata_eff;
            CSR_UCAUSE  : ucause_r   <= csr_wdata_eff;
            CSR_UTVAL   : utval_r    <= csr_wdata_eff;
            CSR_UIP     : uip_r      <= csr_wdata_eff;
            CSR_MEDELEG : medeleg_r  <= csr_wdata_eff;
            default     : ;
          endcase
        end
      end
    end
  end else begin : g_no_ntrap
    // tie N state to 0 so reads are clean and delegation never fires
    always_comb begin
      utvec_r='0; uepc_r='0; ucause_r='0; utval_r='0; uscratch_r='0;
      medeleg_r='0; uie_r='0; uip_r='0; ustatus_uie=1'b0; ustatus_upie=1'b0;
    end
  end endgenerate

  // ==========================================================================
  // Debug hardware triggers (Sdtrig / mcontrol6) — five_sipp_esr-local unit.
  // Evaluated on the instruction in EX. An execute (PC) trigger checks idex_pc;
  // a load/store (address) trigger checks the EX-computed data address alu_y.
  // A match with action=1 enters Debug Mode (like ebreak-to-debug); action=0
  // raises a breakpoint exception. Either way the matched instruction is
  // squashed BEFORE it commits (never advances to MEM) — "before" timing.
  // ==========================================================================
  localparam int unsigned NTRIG = 2;
  wire [NTRIG-1:0] trig_fire_mask;
  // only check when EX holds a genuine, non-frozen instruction that isn't already
  // (architecturally) trapping and we're not already in/entering debug.
  wire trig_chk_valid = ex_v && !ex_freeze && !dbg_mode && !irq_now;
  wire trig_ldst_ok   = !acc_fetch_fault && !illegal_all;
  // LR is a load, SC a store, an AMO both.
  wire trig_mem_re = idex_valid && (idex_mem_re || (idex_is_amo && !idex_is_sc));
  wire trig_mem_we = idex_valid && (idex_mem_we || (idex_is_amo && !idex_is_lr));

  five_sipp_esr_trigger #(.NTRIG(NTRIG)) u_trig (
    .clk(clk), .rst(rst),
    .csr_addr(csr_addr_q),
    .csr_rdata(trig_csr_rdata),
    .csr_we(csr_we_eff && is_trig_csr),
    .csr_wdata(dbg_mode ? dbg_ar_wdata : csr_wval),
    .chk_valid(trig_chk_valid),
    .chk_ldst_ok(trig_ldst_ok),
    .chk_umode(cur_priv == 2'b00),
    .chk_pc(idex_pc),
    .chk_mem_re(trig_mem_re),
    .chk_mem_we(trig_mem_we),
    .chk_mem_base(fwd_rs1), .chk_mem_offs(idex_imm),
    .trig_exec(trig_exec),
    .trig_exec_dbg(trig_exec_dbg),
    .trig_ldst(trig_ldst),
    .trig_ldst_dbg(trig_ldst_dbg),
    .trig_fire_mask(trig_fire_mask),
    .hit_set(trig_exec || trig_ldst),
    .hit_mask(trig_fire_mask)
  );

  // A trigger fires this cycle (either execute or load/store match).
  // action=1 => enter debug mode (independent of dcsr.ebreakm, which is
  // EBREAK-specific); action=0 => breakpoint exception.
  // A data watchpoint needs the load/store address, which is known late in EX. Only
  // logic that memory instructions use may depend on it: CSR writes, xRET and
  // predictor updates look at the early part alone.
  assign trig_x_dbg    = trig_exec && trig_exec_dbg;
  assign trig_to_debug = trig_x_dbg || (trig_ldst && trig_ldst_dbg);

  // Redirect resolution (EX)
  wire [XLEN-1:0] jalr_target = {ls_addr[XLEN-1:1], 1'b0};       // rs1 + imm
  wire [XLEN-1:0] br_target   = idex_br_target;
  wire [XLEN-1:0] seq_next    = idex_seq_next;

  // Actual next-PC for the branch/jal in EX.
  wire            br_actual_taken = idex_is_jal || (idex_is_branch && br_taken);
  wire [XLEN-1:0] br_actual_next  = br_actual_taken ? br_target : seq_next;
  wire            pred_tgt_ok     = (idex_pred_target == br_target);
  // Fetch followed idex_pred_target if predicted taken, seq_next otherwise.
  // Non-control-flow instructions can carry a stale BTB prediction after code was
  // modified (FENCE.I): they must be corrected as well.
  wire            is_cti          = idex_is_branch | idex_is_jal | idex_is_jalr;
  wire            br_mispredict   = br_actual_taken ? !(idex_pred_taken && pred_tgt_ok)
                                                    : idex_pred_taken;
  wire            jalr_mispredict = !idex_pred_taken || (idex_pred_target != jalr_target);

  // FENCE.I (Zifencei): MISC-MEM funct3=001. Flush the younger fetched
  // instruction and refetch from pc+4 (instructions are always 32-bit).

  always_comb begin
    redirect        = 1'b0;
    redirect_target = '0;
    if (ex_v && !ex_freeze) begin
      if (ex_trap) begin
        // delegated-to-U exceptions vector to utvec; non-delegated to mtvec.
        redirect = 1'b1; redirect_target = deleg_trap ? utvec_r : mtvec_w;
      end else if (take_irq) begin
        redirect = 1'b1; redirect_target = irq_tgt_q;
      end else if (is_uret) begin
        redirect = 1'b1; redirect_target = uepc_r;
      end else if (idex_is_mret) begin
        redirect = 1'b1; redirect_target = mepc_w;
      end else if (idex_is_jalr) begin
        redirect = jalr_mispredict; redirect_target = jalr_target;
      end else if (idex_is_jal || idex_is_branch) begin
        redirect = br_mispredict; redirect_target = br_actual_next;
      end else if (idex_is_fencei) begin
        redirect = 1'b1; redirect_target = seq_next;
      end else if (idex_pred_taken && !is_cti) begin
        redirect = 1'b1; redirect_target = seq_next;
      end
    end
  end

  // The redirect is applied from a register: it cuts the compare -> next-PC ->
  // memory-address path in two. ex_v squashes the instruction that entered EX
  // meanwhile, so nothing on the wrong path has a side effect.
  always_ff @(posedge clk) begin
    if (rst) rdr_q <= 1'b0;
    // entering debug mode flushes the younger instructions the same way
    else     rdr_q <= redirect || to_debug_now;
    rdr_tgt_q <= to_debug_now ? idex_pc : redirect_target;
  end

  // ---- branch-predictor update signals (consumed by the predictor always_ff) --
  always_comb begin
    bp_upd_en     = ex_v && !ex_freeze && !ex_trap_e && !irq_now && is_cti;
    bp_upd_cond   = idex_is_branch;
    bp_upd_taken  = br_actual_taken;
    bp_upd_pc     = idex_pc;
    bp_upd_target = idex_is_jalr ? jalr_target : br_target;
    bp_upd_isjal  = idex_is_jal | idex_is_jalr;
    bp_upd_ghist  = idex_ghist;
  end

  // EX result select (non-memory, non-md)
  logic [XLEN-1:0] ex_result;
  always_comb begin
    unique case (idex_wb_sel)
      WB_PC4 : ex_result = idex_seq_next;   // link = PC + (2 or 4)
      WB_CSR : ex_result = csr_rdata;
      WB_MD  : ex_result = md_result;     // valid the cycle md_done is high
      default: ex_result = alu_y;         // WB_ALU (and WB_MEM uses addr below)
    endcase
  end

  // ---- pipelined multiplier: four partial products registered at the end of EX
  // (DSP output registers), summed in MEM. Fully pipelined, one-cycle use delay.
  wire               mul_sa = (idex_md_op == MD_MULH) || (idex_md_op == MD_MULHSU);
  wire               mul_sb = (idex_md_op == MD_MULH);
  wire signed [16:0] mul_ah = {mul_sa & fwd_rs1[31], fwd_rs1[31:16]};
  wire signed [16:0] mul_bh = {mul_sb & fwd_rs2[31], fwd_rs2[31:16]};
  wire signed [16:0] mul_al = {1'b0, fwd_rs1[15:0]};
  wire signed [16:0] mul_bl = {1'b0, fwd_rs2[15:0]};
  (* use_dsp = "yes" *) logic signed [33:0] mul_ll, mul_lh, mul_hl, mul_hh;
  always_ff @(posedge clk) begin
    if (!mem_beat_stall) begin
      mul_ll <= mul_al * mul_bl;
      mul_lh <= mul_al * mul_bh;
      mul_hl <= mul_ah * mul_bl;
      mul_hh <= mul_ah * mul_bh;
    end
  end
  wire signed [34:0] mul_mid = mul_lh + mul_hl;
`ifndef RISCV_FORMAL_ALTOPS
  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};
`else
  // riscv-formal alternative operations: keep the pipeline, replace the arithmetic
  logic [31:0] alt_mul;
  always_ff @(posedge clk) if (!mem_beat_stall) unique case (idex_md_op)
    MD_MULH  : alt_mul <= (fwd_rs1 + fwd_rs2) ^ 32'hf6583fb7;
    MD_MULHSU: alt_mul <= (fwd_rs1 - fwd_rs2) ^ 32'hecfbe137;
    MD_MULHU : alt_mul <= (fwd_rs1 + fwd_rs2) ^ 32'h949ce5e8;
    default  : alt_mul <= (fwd_rs1 + fwd_rs2) ^ 32'h5876063e;
  endcase
  wire        [63:0] mul_p   = {alt_mul, alt_mul};
`endif

  // ---- data-memory address phase (EX) ---------------------------------------
  // LR/SC reservation (single hart), resolved here so SC knows before it writes.
  logic            resv_valid;
  logic [XLEN-1:2] resv_addr;
  wire             sc_ok   = resv_valid && (resv_addr == fwd_rs1[XLEN-1:2]);
  wire             ex_mem_go = ex_v && !ex_freeze && !ex_trap && !to_debug_now && !irq_now;
  wire             ex_re   = idex_mem_re || (idex_is_amo && !idex_is_sc);
  wire             ex_we   = idex_mem_we || (idex_is_sc && sc_ok);
  wire [1:0]       st_off  = ls_addr[1:0];
  // unshifted byte mask (used for RVFI) and the byte lanes of the first word
  wire [3:0]       ex_be   = !idex_mem_we ? 4'b0000 : (idex_mem_width == 2'd0) ? 4'b0001 :
                             (idex_mem_width == 2'd1) ? 4'b0011 : 4'b1111;
  wire [3:0]       ex_lane = idex_is_sc ? 4'b1111 : (ex_be << st_off);
  wire [XLEN-1:0]  ex_wdata = fwd_rs2 << {st_off, 3'b000};

  always_ff @(posedge clk) begin
    if (rst) resv_valid <= 1'b0;
    else if (ex_mem_go) begin
      if (idex_is_lr)                             resv_valid <= 1'b1;
      else if (idex_is_sc || idex_mem_we || idex_is_amo_rmw) resv_valid <= 1'b0;
      if (idex_is_lr) resv_addr <= fwd_rs1[XLEN-1:2];
    end
  end

  // EX/MEM register
  // Bubble when EX has no valid instr, is flushed by its own trap/redirect is
  // fine (the instr still commits its side effects), or while md is stalling.
  // EBREAK-to-debug (and a hardware trigger-to-debug) is squashed (converted to
  // a halt, never advances to MEM). A trigger-to-exception path leaves ex_commit
  // asserted but the EX/MEM latch zeroes its mem/reg writes via !ex_trap, so no
  // architectural side effect escapes.
  // An instruction that gives way to an interrupt never advances either.
  wire ex_commit = ex_v && !md_stall && !to_debug_now && !irq_now;

  always_ff @(posedge clk) begin
    if (rst) begin
      exmem_valid <= 1'b0;
    end else if (mem_beat_stall) begin
      // hold the misaligned load/store in MEM for its 2nd beat (no new instr in)
      exmem_valid <= exmem_valid;
    end else begin
      exmem_valid        <= ex_commit;
      exmem_pc           <= idex_pc;
      exmem_instr        <= idex_instr;
      exmem_result       <= (idex_mem_re || idex_mem_we || idex_is_amo) ? ls_addr : ex_result;
      exmem_store_data   <= fwd_rs2;
      exmem_be           <= ex_be;
      exmem_addr_lo      <= st_off;
      exmem_rd           <= idex_rd;
      // a trapping instruction writes no register
      exmem_reg_we       <= idex_reg_we && !ex_trap;
      exmem_mem_re       <= idex_mem_re && !ex_trap;
      exmem_mem_we       <= idex_mem_we && !ex_trap;
      exmem_mem_width    <= idex_mem_width;
      exmem_mem_unsigned <= idex_mem_unsigned;
      // AMO: carry the type + operands (address = rs1, data = rs2); suppressed on trap
      exmem_is_amo       <= idex_is_amo && !ex_trap;
      exmem_is_lr        <= idex_is_lr;
      exmem_is_sc        <= idex_is_sc;
      exmem_is_amo_rmw   <= idex_is_amo_rmw;
      exmem_amo_f5       <= idex_amo_f5;
      exmem_sc_ok        <= sc_ok;
      exmem_is_mul       <= idex_is_mul;
      exmem_is_late      <= idex_is_late;
      exmem_alu_op       <= idex_alu_op;
      exmem_opa          <= fwd_rs1;
      exmem_mul_hi       <= (idex_md_op != MD_MUL);
      // Zihpm: a conditional branch that resolved taken (jal excluded)
      exmem_br_taken     <= idex_is_branch && br_taken;
`ifdef RISCV_FORMAL
      exmem_rs1     <= idex_rs1;   exmem_rs2  <= idex_rs2;
      exmem_rs1v    <= fwd_rs1;    exmem_rs2v <= fwd_rs2;
      // pc_wdata = architectural next-PC: taken target for a taken branch/jal, the
      // computed jalr_target for a JALR (whether or not a RAS hit avoided the flush),
      // else the resolved redirect, else seq.
      exmem_pcw     <= (idex_is_branch || idex_is_jal) ? br_actual_next
                     : idex_is_jalr ? jalr_target
                     : redirect ? redirect_target : idex_seq_next;
      exmem_u2      <= idex_u2;
      exmem_raw     <= idex_raw;   exmem_mode <= cur_priv;
      exmem_trap    <= ex_trap;    exmem_entry<= ex_trap; exmem_first <= irq_first;
      exmem_memaddr <= ls_addr;
`endif
    end
  end

  // ==========================================================================
  // MEM stage — unified shift path; a misaligned access takes a 2nd beat.
  // ==========================================================================
  // A misaligned data access crosses a word boundary (word at off!=0, or half
  // at off=3). It reads/writes two words over two cycles; the pipeline freezes
  // for the extra beat via mem_beat_stall.
  wire mem_mis = exmem_valid && (exmem_mem_re || exmem_mem_we) &&
                 ((exmem_mem_width==2'd2 && exmem_addr_lo!=2'b00) ||
                  (exmem_mem_width==2'd1 && exmem_addr_lo==2'b11));

  // ---- multi-beat accesses --------------------------------------------------
  // The first word is requested by EX. While MEM needs the bus again, EX is
  // frozen (mem_beat_stall) and MEM drives the address phase:
  //   misaligned : beat 0 keeps word 0 and requests word 1, beat 1 completes
  //   AMO<op>    : beat 0 keeps the old word, beat 1 writes op(old, rs2),
  //                beat 2 completes
  wire             amo_here  = exmem_valid && exmem_is_amo;
  wire             amo_rmw   = amo_here && exmem_is_amo_rmw;
  wire             mis_b0    = mem_mis && (mbeat == 2'd0);
  wire             amo_store = amo_rmw && (mbeat == 2'd1);
  logic [XLEN-1:0] exmem_amo_b;
  assign exmem_amo_b = exmem_store_data;
  logic [XLEN-1:0] amo_res;    // op(old word, rs2)
  always_comb unique case (exmem_amo_f5)
    5'b00001: amo_res = exmem_amo_b;                                          // SWAP
    5'b00000: amo_res = ld_w0 + exmem_amo_b;                                  // ADD
    5'b00100: amo_res = ld_w0 ^ exmem_amo_b;                                  // XOR
    5'b01100: amo_res = ld_w0 & exmem_amo_b;                                  // AND
    5'b01000: amo_res = ld_w0 | exmem_amo_b;                                  // OR
    5'b10000: amo_res = ($signed(ld_w0) < $signed(exmem_amo_b)) ? ld_w0 : exmem_amo_b; // MIN
    5'b10100: amo_res = ($signed(ld_w0) > $signed(exmem_amo_b)) ? ld_w0 : exmem_amo_b; // MAX
    5'b11000: amo_res = (ld_w0 < exmem_amo_b) ? ld_w0 : exmem_amo_b;          // MINU
    5'b11100: amo_res = (ld_w0 > exmem_amo_b) ? ld_w0 : exmem_amo_b;          // MAXU
    default:  amo_res = exmem_amo_b;
  endcase

  assign mem_beat_stall = mis_b0 || (amo_rmw && (mbeat != 2'd2));

  always_ff @(posedge clk) begin
    if (rst) begin mbeat <= 2'd0; ld_w0 <= 32'b0; end
    else begin
      if (mem_beat_stall && mbeat == 2'd0) ld_w0 <= dmem_rdata;   // first word
      mbeat <= mem_beat_stall ? (mbeat + 2'd1) : 2'd0;
    end
  end

  // second word of a misaligned store: the bytes shifted out of the first one
  wire [63:0] st_win = {32'b0, exmem_store_data} << {exmem_addr_lo, 3'b000};
  wire [7:0]  be_win = {4'b0, exmem_be} << exmem_addr_lo;

  assign dmem_addr  = mem_beat_stall ? {exmem_result[XLEN-1:2] + (amo_rmw ? 30'd0 : 30'd1), 2'b00}
                                     : {ls_addr[XLEN-1:2], 2'b00};
  assign dmem_re    = mem_beat_stall ? (mis_b0 && exmem_mem_re) : (ex_mem_go && ex_re);
  assign dmem_we    = mem_beat_stall ? ((mis_b0 && exmem_mem_we) || amo_store)
                                     : (ex_mem_go && ex_we);
  assign dmem_be    = mem_beat_stall ? (amo_rmw ? 4'b1111 : be_win[7:4]) : ex_lane;
  assign dmem_wdata = mem_beat_stall ? (amo_rmw ? amo_res : st_win[63:32]) : ex_wdata;

  // load assembly: {word1,word0} >> off*8, then width-extract
  wire [63:0] ld_comb = mbeat[0] ? {dmem_rdata, ld_w0} : {32'b0, dmem_rdata};
  wire [63:0] ld_sh   = ld_comb >> {exmem_addr_lo, 3'b000};
  wire [7:0]  lb_byte = ld_sh[7:0];
  wire [15:0] lh_half = ld_sh[15:0];
  wire [XLEN-1:0] load_data =
      (exmem_mem_width == 2'd0)
        ? (exmem_mem_unsigned ? {24'b0, lb_byte} : {{24{lb_byte[7]}}, lb_byte})
      : (exmem_mem_width == 2'd1)
        ? (exmem_mem_unsigned ? {16'b0, lh_half} : {{16{lh_half[15]}}, lh_half})
      : ld_sh[31:0];

  // AMO writeback: LR -> loaded word; SC -> 0 (ok) / 1 (fail); AMO<op> -> old word
  wire [XLEN-1:0] amo_wb = exmem_is_lr ? dmem_rdata
                         : exmem_is_sc ? {31'd0, !exmem_sc_ok}
                         :               ld_w0;
  // CLZ/CTZ/CPOP/CLMUL*: evaluated here on registered operands (one-cycle use delay)
  wire [XLEN-1:0] late_y;
  five_sipp_esr_bitmanip u_late (.op(exmem_alu_op), .a(exmem_opa), .b(exmem_store_data), .y(late_y));
  wire [XLEN-1:0] mem_result = amo_here     ? amo_wb
                             : exmem_mem_re  ? load_data
                             : exmem_is_late ? late_y
                             : exmem_is_mul  ? (exmem_mul_hi ? mul_p[63:32] : mul_p[31:0])
                             :                 exmem_result;

  // MEM/WB register
  always_ff @(posedge clk) begin
    if (rst) begin
      memwb_valid <= 1'b0;
    end else if (mem_beat_stall) begin
      memwb_valid <= 1'b0;             // 1st beat cycle: nothing retires yet
    end else begin
      memwb_valid  <= exmem_valid;
      memwb_pc     <= exmem_pc;
      memwb_instr  <= exmem_instr;
      memwb_result <= mem_result;
      memwb_rd     <= exmem_rd;
      memwb_reg_we <= exmem_reg_we;
      memwb_br_taken <= exmem_br_taken;
`ifdef RISCV_FORMAL
      memwb_rs1  <= exmem_rs1;   memwb_rs2  <= exmem_rs2;
      memwb_rs1v <= exmem_rs1v;  memwb_rs2v <= exmem_rs2v;
      memwb_pcw  <= exmem_pcw;   memwb_trap <= exmem_trap;  memwb_entry <= exmem_entry; memwb_first <= exmem_first;
      // Memory fields use the unaligned RVFI convention: byte address, lanes from bit 0.
      memwb_memaddr <= exmem_memaddr;
      memwb_memre   <= exmem_mem_re || (amo_here && !exmem_is_sc);
      memwb_memwe   <= exmem_mem_we || amo_rmw || (amo_here && exmem_is_sc && exmem_sc_ok);
      memwb_mw      <= exmem_mem_width;
      memwb_amo_wr  <= amo_here;
      memwb_wmask   <= amo_here ? 4'b1111 : exmem_be;
      memwb_wdata   <= amo_rmw ? amo_res : exmem_store_data;
      memwb_rdata   <= amo_rmw ? ld_w0 : (ld_comb >> {exmem_addr_lo, 3'b000});
      memwb_u2      <= exmem_u2;
      memwb_raw     <= exmem_raw;  memwb_mode <= exmem_mode;
`endif
    end
  end

  // ==========================================================================
  // WB stage
  // ==========================================================================
  assign rf_we = memwb_valid && memwb_reg_we;
  assign rf_wa = memwb_rd;
  assign rf_wd = memwb_result;

  // Retire trace
  assign retire_valid  = memwb_valid;
  assign retire_pc     = memwb_pc;
  assign retire_instr  = memwb_instr;
  assign retire_rd_we  = memwb_valid && memwb_reg_we && (memwb_rd != 5'd0);
  assign retire_rd     = memwb_rd;
  assign retire_rd_val = memwb_result;

  // ---- debug controller: drain-to-halt / resume / single-step --------------
  always_ff @(posedge clk) begin
    if (rst) begin
      dbg_mode<=1'b0; halt_req<=1'b0; step_active<=1'b0;
      dpc<='0; dscratch0<='0; dcsr_ebreakm<=1'b0; dcsr_step<=1'b0; dcsr_cause<=3'd0;
      dbg_ar_busy<=1'b0; dbg_ar_done<=1'b0; dpc_cap_valid<=1'b0; dpc_cap<='0;
      dbg_ebrk_cause<=1'b0;
    end else begin
      dbg_ar_done <= 1'b0;
      if (dbg_do) begin
        dbg_ar_busy <= 1'b1;
        dbg_ar_done <= 1'b1;
        if (dbg_ar_write && dbg_ar_csr) unique case (dbg_ar_regno)
          12'h7b0: begin dcsr_ebreakm<=dbg_ar_wdata[15]; dcsr_step<=dbg_ar_wdata[2]; end
          12'h7b1: dpc       <= dbg_ar_wdata;
          12'h7b2: dscratch0 <= dbg_ar_wdata;
          default: ;
        endcase
      end
      if (!dbg_ar_valid) dbg_ar_busy <= 1'b0;

      if (!dbg_mode) begin
        if (dbg_haltreq)     halt_req <= 1'b1;
        if (ebreak_to_debug) begin halt_req<=1'b1; dpc_cap<=idex_pc; dpc_cap_valid<=1'b1; dbg_ebrk_cause<=1'b1; end
        // hardware trigger (action=1): capture the matched instruction's PC as dpc
        // and record dcsr.cause=2 (trigger). Priority under an EBREAK the same cycle.
        else if (trig_to_debug) begin halt_req<=1'b1; dpc_cap<=idex_pc; dpc_cap_valid<=1'b1; dbg_ebrk_cause<=1'b0; end
        if (step_halt_now)   halt_req <= 1'b1;
      end
      if (halt_req && !dbg_mode && pipe_drained) begin
        dbg_mode      <= 1'b1;
        halt_req      <= 1'b0;
        dpc           <= dpc_cap_valid ? dpc_cap : pc;
        // dcsr.cause: 1=ebreak, 2=trigger, 3=haltreq, 4=step
        dcsr_cause    <= dpc_cap_valid ? (dbg_ebrk_cause ? 3'd1 : 3'd2)
                                       : (step_active ? 3'd4 : 3'd3);
        step_active   <= 1'b0;
        dpc_cap_valid <= 1'b0;
      end
      if (dbg_mode && dbg_resumereq) begin
        dbg_mode    <= 1'b0;
        step_active <= dcsr_step;
      end
    end
  end

  // ==========================================================================
  // Branch-predictor state update (BHT gshare counters + BTB + GHR)
  // ==========================================================================
  generate if (BPRED) begin : g_bpred
    // update indices use the GHR snapshot captured when THIS branch was fetched.
    // Halfword-granular (bit 1 included) to match the IF-stage lookup — see the
    // aliasing note there; the read and write indexing MUST agree.
    wire [BHT_BITS-1:0] bht_wr_idx = bp_upd_pc[BHT_BITS:1] ^ BHT_BITS'(bp_upd_ghist);
    wire [BTB_BITS-1:0] btb_wr_idx = btb_idx(bp_upd_pc);
    wire [1:0] ctr_n = bp_upd_taken ? ((idex_ctr == 2'b11) ? 2'b11 : idex_ctr + 2'b01)
                                    : ((idex_ctr == 2'b00) ? 2'b00 : idex_ctr - 2'b01);
    wire is_ret_ex = idex_is_jalr && ((idex_rs1 == 5'd1) || (idex_rs1 == 5'd5)) &&
                     !((idex_rd == 5'd1) || (idex_rd == 5'd5));
    wire btb_we = bp_upd_en && (bp_upd_taken || bp_upd_isjal);
    // Counters start weakly not-taken; a wrong start value only costs cycles.
    integer bi;
    initial for (bi = 0; bi < BHT_ENTRIES; bi = bi + 1) bht[bi] = 2'b01;
    always_ff @(posedge clk) begin
      if (bp_upd_en && bp_upd_cond) bht[bht_wr_idx] <= ctr_n;
      if (btb_we) begin
        btb_tag[btb_wr_idx] <= btb_tagf(bp_upd_pc);
        btb_tgt[btb_wr_idx] <= bp_upd_target[XLEN-1:1];
        btb_typ[btb_wr_idx] <= is_ret_ex ? BT_RET : bp_upd_isjal ? BT_JUMP : BT_BRANCH;
      end
      if (rst) begin
        ghist <= '0; btb_valid <= '0;
      end else begin
        if (bp_upd_en && bp_upd_cond) ghist <= {ghist[GHR_BITS-2:0], bp_upd_taken};
        if (btb_we) btb_valid[btb_wr_idx] <= 1'b1;
      end
    end
  end else begin : g_no_bpred
    assign btb_valid = '0;
    assign ghist = '0;
  end endgenerate

`ifdef RISCV_FORMAL
  always_ff @(posedge clk)
    if (rst) irq_first <= 1'b0;
    else if (take_irq) irq_first <= 1'b1;
    else if (ex_commit && !mem_beat_stall) irq_first <= 1'b0;
  always_ff @(posedge clk) begin
    if (rst) begin rvfi_order_r <= 64'd0; rvfi_intr_r <= 1'b0; end
    else if (memwb_valid) begin
      rvfi_order_r <= rvfi_order_r + 64'd1;
      rvfi_intr_r  <= memwb_entry;
    end
  end
  wire [3:0] rvfi_rmask = memwb_amo_wr     ? 4'b1111 :
                          (memwb_mw==2'd0) ? 4'b0001 : (memwb_mw==2'd1) ? 4'b0011 : 4'b1111;
  wire memwb_rdwe = memwb_valid && memwb_reg_we && (memwb_rd != 5'd0);
  assign rvfi_valid     = memwb_valid;
  assign rvfi_order     = rvfi_order_r;
  assign rvfi_insn      = memwb_raw;
  assign rvfi_trap      = memwb_trap;
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = rvfi_intr_r | memwb_first;
  assign rvfi_mode      = memwb_mode;
  assign rvfi_ixl       = 2'b01;
  // RVFI: a source register the instruction does not read is reported as x0 / 0.
  wire [6:0] rvfi_opc  = memwb_instr[6:0];
  wire       rvfi_u1   = !(rvfi_opc == 7'b0110111 || rvfi_opc == 7'b0010111 || rvfi_opc == 7'b1101111);
  wire       rvfi_u2   = memwb_u2;
  assign rvfi_rs1_addr  = rvfi_u1 ? memwb_rs1 : 5'd0;
  assign rvfi_rs2_addr  = rvfi_u2 ? memwb_rs2 : 5'd0;
  assign rvfi_rs1_rdata = (rvfi_u1 && memwb_rs1 != 5'd0) ? memwb_rs1v : 32'd0;
  assign rvfi_rs2_rdata = (rvfi_u2 && memwb_rs2 != 5'd0) ? memwb_rs2v : 32'd0;
  assign rvfi_rd_addr   = memwb_rdwe ? memwb_rd     : 5'd0;
  assign rvfi_rd_wdata  = memwb_rdwe ? memwb_result : 32'd0;
  assign rvfi_pc_rdata  = memwb_pc;
  assign rvfi_pc_wdata  = memwb_pcw;
  assign rvfi_mem_addr  = memwb_memaddr;
  assign rvfi_mem_rmask = memwb_memre ? rvfi_rmask  : 4'd0;
  assign rvfi_mem_wmask = memwb_memwe ? memwb_wmask : 4'd0;
  assign rvfi_mem_rdata = memwb_rdata;
  assign rvfi_mem_wdata = memwb_wdata;
`endif
endmodule
