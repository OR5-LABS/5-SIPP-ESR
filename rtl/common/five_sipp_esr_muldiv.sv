// ============================================================================
// five_sipp_esr_muldiv.sv — RV32M divide/remainder unit (multi-cycle).
//
//   * MUL family : not here. Multiplies are pipelined in the core (EX -> MEM).
//   * DIV family : iterative shift-subtract over absolute values (32 steps) plus a
//                  sign-fixup cycle. Implements RISC-V div-by-zero/overflow.
//
// Handshake: pulse `start` for one cycle with op/a/b valid. `busy` stays high
// while computing; `done` pulses for one cycle when `result` is valid.
// ============================================================================
`include "five_sipp_esr_pkg.sv"

module five_sipp_esr_muldiv
  import five_sipp_esr_pkg::*;
(
  input  logic              clk,
  input  logic              rst,
  input  logic              start,
  input  md_op_e            op,
  input  logic [XLEN-1:0]   a,
  input  logic [XLEN-1:0]   b,
  output logic              busy,
  output wire               done,
  output wire  [XLEN-1:0]   result
);
  typedef enum logic [1:0] { S_IDLE, S_NORM, S_DIV, S_FIN } state_e;
  state_e state;

  md_op_e          op_q;
  logic [XLEN-1:0] a_q, b_q;

  // ---- division working state ----------------------------------------------
  logic [4:0]      bit_idx;       // current dividend bit (31 .. 0)
  logic [XLEN-1:0] dividend_mag;  // |dividend|
  logic [XLEN-1:0] divisor_mag;   // |divisor|
  logic [XLEN-1:0] quotient_q;
  logic [XLEN:0]   rem_q;         // 33-bit running remainder
  logic            neg_quot, neg_rem;
  logic            div_by_zero, div_overflow;
  logic [XLEN-1:0] dividend_raw;

  wire  [31:0]     rem_lo = rem_q[XLEN-1:0];
  wire  [XLEN:0]   rem_shifted = {rem_lo, dividend_mag[bit_idx]};

  // Skip the dividend's leading zeros: find its top set bit and start there.
  logic [4:0] msb;
  always_comb begin
    msb = 5'd0;
    for (int i = 1; i < 32; i++) if (dividend_mag[i]) msb = 5'(i);
  end

  assign busy = (state != S_IDLE);

  logic            done_q;
  logic [XLEN-1:0] result_q;
  assign done   = done_q;
  assign result = result_q;

  always_ff @(posedge clk) begin
    if (rst) begin
      state  <= S_IDLE;
      done_q   <= 1'b0;
      result_q <= '0;
    end else begin
      done_q <= 1'b0;
      case (state)
        // ---------------------------------------------------------------
        S_IDLE: if (start) begin
          op_q <= op;
          a_q  <= a;
          b_q  <= b;
          begin
            div_by_zero  <= (b == 32'd0);
            div_overflow <= ((op == MD_DIV || op == MD_REM) &&
                             (a == 32'h8000_0000) && (b == 32'hFFFF_FFFF));
            dividend_raw <= a;
            dividend_mag <= ((op==MD_DIV || op==MD_REM) && a[31]) ? (~a + 1'b1) : a;
            divisor_mag  <= ((op==MD_DIV || op==MD_REM) && b[31]) ? (~b + 1'b1) : b;
            quotient_q   <= '0;
            rem_q        <= '0;
            neg_quot     <= (op==MD_DIV) && (a[31] ^ b[31]);
            neg_rem      <= (op==MD_REM) && a[31];
            state        <= S_NORM;
          end
        end
        // ---------------------------------------------------------------
        S_NORM: begin
          bit_idx <= msb;
          state   <= S_DIV;
        end
        // ---------------------------------------------------------------
`ifdef RISCV_FORMAL_ALTOPS
        // riscv-formal alternative operations: same handshake, no iteration
        S_DIV: begin
          unique case (op_q)
            MD_DIV  : result_q <= (a_q - b_q) ^ 32'h7f8529ec;
            MD_DIVU : result_q <= (a_q - b_q) ^ 32'h10e8fd70;
            MD_REM  : result_q <= (a_q - b_q) ^ 32'h8da68fa5;
            default : result_q <= (a_q - b_q) ^ 32'h3138d0e1;
          endcase
          done_q <= 1'b1;
          state  <= S_IDLE;
        end
`else
        S_DIV: begin
          if (div_by_zero) begin
            result_q <= (op_q == MD_DIV)  ? 32'hFFFF_FFFF :
                      (op_q == MD_DIVU) ? 32'hFFFF_FFFF : dividend_raw;
            done_q   <= 1'b1;
            state  <= S_IDLE;
          end else if (div_overflow) begin
            result_q <= (op_q == MD_DIV) ? 32'h8000_0000 : 32'd0;
            done_q   <= 1'b1;
            state  <= S_IDLE;
          end else begin
            if (rem_shifted >= {1'b0, divisor_mag}) begin
              rem_q      <= rem_shifted - {1'b0, divisor_mag};
              quotient_q <= (quotient_q << 1) | 32'd1;
            end else begin
              rem_q      <= rem_shifted;
              quotient_q <= (quotient_q << 1);
            end
            if (bit_idx == 5'd0) state   <= S_FIN;
            else                 bit_idx <= bit_idx - 1'b1;
          end
        end
`endif
        // ---------------------------------------------------------------
        S_FIN: begin
          unique case (op_q)
            MD_DIV  : result_q <= neg_quot ? (~quotient_q + 1'b1) : quotient_q;
            MD_DIVU : result_q <= quotient_q;
            MD_REM  : result_q <= neg_rem  ? (~rem_lo + 1'b1) : rem_lo;
            default : result_q <= rem_lo;        // REMU
          endcase
          done_q  <= 1'b1;
          state <= S_IDLE;
        end
        default: state <= S_IDLE;
      endcase
    end
  end
endmodule
