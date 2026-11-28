// ============================================================================
// tb_five_sipp_esr_arch.sv -- architectural compliance testbench for 5-SIPP-ESR.
//
//   sim/tb_five_sipp_esr_arch +IMEM=<hex> +SIGNATURE=<sig_out> \
//                             +SIG_BEGIN=0x... +SIG_END=0x...
//
// Instantiates five_sipp_esr_soc (reset PC 0x0000_0000, tohost 0x2000_0000)
// with a 2 MB IMEM/DRAM, because the default 64 KB IMEM is too small for the
// larger riscv-arch-test images (branch/jal tests are 0.2-1.7 MB). The test
// image is linked at 0x0 and holds code, data and signature in IMEM. The
// SoC drops data stores to the IMEM range, so this testbench mirrors them
// into IMEM (one unified code+data RAM, as in fpga/five_sipp_esr_fpga.sv and
// the +IMEM_RW mode of tb_five_sipp_esr.sv). A store to tohost ends the run:
// 1 = PASS. The words in [SIG_BEGIN, SIG_END) are then written to the
// signature file.
// ============================================================================
`timescale 1ns/1ps

module tb_five_sipp_esr_arch;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  localparam int MEM_WORDS = 524288;          // 2 MB

  logic [31:0] tohost;
  logic        tohost_we;

  five_sipp_esr_soc #(.IMEM_WORDS(MEM_WORDS), .DRAM_WORDS(MEM_WORDS)) dut (
    .clk(clk), .rst(rst),
    .tck(1'b0), .tms(1'b0), .tdi(1'b0), .tdo(),
    .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(), .retire_pc(), .retire_instr(),
    .retire_rd_we(), .retire_rd(), .retire_rd_val()
  );

  // unified code+data RAM: mirror data stores to the IMEM range into IMEM
  always @(posedge clk) begin
    if (!rst && dut.dmem_we && dut.in_imem) begin
      if (dut.dmem_be[0]) dut.imem[dut.imem_didx][7:0]   <= dut.dmem_wdata[7:0];
      if (dut.dmem_be[1]) dut.imem[dut.imem_didx][15:8]  <= dut.dmem_wdata[15:8];
      if (dut.dmem_be[2]) dut.imem[dut.imem_didx][23:16] <= dut.dmem_wdata[23:16];
      if (dut.dmem_be[3]) dut.imem[dut.imem_didx][31:24] <= dut.dmem_wdata[31:24];
    end
  end

  string imem_file, sig_file;
  integer sig_begin = 0, sig_end = 0;
  integer sig_fd;
  integer i, cycle = 0;
  integer max_cycles = 20000000;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("FATAL: no +IMEM=<file> given");
      $finish;
    end
    if ($value$plusargs("MAXCYCLES=%d", max_cycles)) ;
    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      dut.imem[i] = 32'h0000_0013;   // NOP fill
      dut.dram[i] = 32'h0;
    end
    $readmemh(imem_file, dut.imem);
    rst = 1'b1;
    repeat (4) @(posedge clk);
    rst = 1'b0;
  end

  task automatic dump_signature;
    if ($value$plusargs("SIGNATURE=%s", sig_file) &&
        $value$plusargs("SIG_BEGIN=0x%x", sig_begin) &&
        $value$plusargs("SIG_END=0x%x", sig_end)) begin
      sig_fd = $fopen(sig_file, "w");
      if (sig_fd) begin
        for (integer a = sig_begin; a < sig_end; a = a + 4)
          $fdisplay(sig_fd, "%08x", dut.imem[a >> 2]);
        $fclose(sig_fd);
      end else begin
        $display("ERROR: could not open signature file: %s", sig_file);
      end
    end
  endtask

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      dump_signature();
      if (tohost == 32'd1) $display("RESULT: PASS");
      else                 $display("RESULT: FAIL code=%0d", tohost);
      $finish;
    end
    if (cycle > max_cycles) begin
      dump_signature();
      $display("RESULT: FAIL timeout imem_addr=%08x", dut.imem_addr);
      $finish;
    end
  end
endmodule
