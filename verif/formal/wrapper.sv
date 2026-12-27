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
  (* keep *) wire        dmem_re, dmem_we, halted, acc_fault;
  (* keep *) wire [3:0]  dmem_be;
  fcore uut (.clk(clock), .rst(reset), .imem_rdata(imem_rdata), .dmem_rdata(dmem_rdata), .irq(irq),
    .imem_addr(imem_addr), .imem_en(imem_en), .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata), .dmem_re(dmem_re),
    .dmem_we(dmem_we), .dmem_be(dmem_be), .halted(halted), .acc_fault(acc_fault),
    `RVFI_CONN);

  // Assumption: software arms no debug trigger and does not write mseccfg (Smepmp).
  // riscv-formal has no model of them. SECURE=0 has no PMP; with SECURE=1 any PMP rules may
  // be written. Triggers and Smepmp are covered by build.sh trigger/priv and lockstep tests.
  wire        is_csr   = rvfi_insn[6:0] == 7'h73 && rvfi_insn[13:12] != 0;
  wire [11:0] csr_addr = rvfi_insn[31:20];
  always @* if (!reset && rvfi_valid)
    assume (!(is_csr && (csr_addr == 12'h7A1 || csr_addr == 12'h747)));

`ifdef FV_SECURE
`ifdef RISCV_FORMAL_INSN_MODEL
  // riscv-formal's instruction models know no PMP. Excluded from the instruction checks, and
  // only there: the one instruction being checked, if it ends in an access fault (cause 1, 5
  // or 7). Other traps, user mode, and access faults of earlier instructions all stay in.
  // pmp_props.sv checks what is excluded here.
  reg [7:0] cyc = 0;
  always @(posedge clock) cyc <= reset ? 8'd1 : cyc + (cyc != 8'hff);
  wire at_check = !reset && cyc == `RISCV_FORMAL_CHECK_CYCLE && rvfi_valid;
  always @* if (at_check) assume (!acc_fault);
  // reachability at the checked cycle (used in cover mode)
  always @* begin
    cover (at_check && rvfi_mode == 2'b00 && !rvfi_trap);
    cover (at_check && rvfi_mode == 2'b11 && !rvfi_trap);
  end
`endif
`endif
endmodule
