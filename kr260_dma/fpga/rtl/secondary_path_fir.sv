`timescale 1ns/1ps
// Phase-4 digital-plant secondary-path model: ysec[n] = dot(s_coef, y_hist),
// e[n] = sat24(d_in - sat24(ysec[n])), matching exactly the closed-loop math
// tb_anc_fxlms_24k_merged.sv already computes in testbench code (s_true,
// a y_hist shift register with y_hist[0] = the current sample, per-term
// mul_q23 saturation, then two more saturations for ysec and e themselves).
//
// Structured as a smaller sibling of anc_fxlms_24k_bram: one shared,
// registered signed DW x DW multiply lane (only one dot product here, no
// second parallel term the way ANC_DOT has y-term/xf-term), pipelined
// 1-tap-per-cycle over a circular y-history buffer (mod_addr addressing,
// same idiom as u_hist/x_hist), with its own coefficient-load window
// (address-counter-plus-data-commit, same pattern as axi_control_regs'
// COEF_ADDR/COEF_DATA).
//
// KR260 port note: zu15mini's original version of this file used the same
// single-cycle full-array reset + zero-latency combinational array reads
// as the pre-port anc_fxlms_24k_bram.sv -- fine on zu15mini's own target,
// but on this project's xck26 it hit the exact same failure mode that
// anc_fxlms_24k_bram.sv needed a full pipeline rework for (163k+ LUTs,
// 0 real BRAM used, arrays dissolved into per-bit registers/mux trees
// instead of Block RAM). Fixed here the same way: a walking-clear reset
// and the canonical UG901 registered-read template for both y_hist and
// s_coef, with the DOT loop re-timed for the added read latency (same
// idx>=1->idx>=2 accumulate-gate shift and idx==S_LEN->idx==S_LEN+1
// termination shift used for ID_DOT/ANC_DOT). coef_load is now only
// accepted while idle (mirrors anc_fxlms_24k_bram.sv's own load_shat
// gate) -- harmless, since software always loads s_test coefficients
// before submitting any samples anyway (see kr260_axil_tool.c's phase4
// command / zu15mini's own phase4_closed_loop_test.c sequence).
module secondary_path_fir #(
  parameter int DW = 24,
  parameter int S_LEN = 750
)(
  input  logic clk,
  input  logic rst_n,

  input  logic coef_load,
  input  logic [$clog2(S_LEN)-1:0] coef_load_addr,
  input  logic signed [DW-1:0] coef_load_data,

  // Accept one (y[n], d[n]) pair per pulse of y_valid_in; d_in is latched
  // the same cycle. Only consumed while idle -- the caller must not pulse
  // y_valid_in again until e_valid_out has fired for the previous one.
  input  logic signed [DW-1:0] y_in,
  input  logic y_valid_in,
  input  logic signed [DW-1:0] d_in,

  output logic signed [DW-1:0] e_out,
  output logic e_valid_out
);
  localparam int AW = $clog2(S_LEN);

  typedef enum logic [1:0] { CLR, IDLE, DOT } fst_t;
  fst_t fst;

  logic [AW:0] idx;
  logic [AW-1:0] clr_idx;
  logic signed [63:0] acc, term;
  logic signed [DW-1:0] d_reg;

  logic signed [63:0]   mac_raw;

  logic [AW-1:0] y_wr_ptr;
  integer addr_int, idx_tap;

  function automatic int mod_addr(int base, int idx, int len);
    int tmp;
    begin
      tmp = base - idx - 1;
      if (tmp < 0) tmp = tmp + len;
      mod_addr = tmp;
    end
  endfunction

  function automatic logic signed [DW-1:0] sat24(input logic signed [63:0] x);
    logic signed [63:0] maxv, minv;
    begin
      maxv = 64'sd8388607;
      minv = -64'sd8388608;
      if (x > maxv)      sat24 = maxv[23:0];
      else if (x < minv) sat24 = minv[23:0];
      else               sat24 = x[23:0];
    end
  endfunction

  // ---------------------------------------------------------------------
  // y_hist / s_coef: single read-write port each, canonical UG901
  // registered-read template, no async reset in the process that writes
  // them (required for BRAM inference) -- addr/we/din driven by the
  // always_comb block below from current FSM state.
  // ---------------------------------------------------------------------
  (* ram_style = "block" *) logic signed [DW-1:0] y_hist [0:S_LEN-1];
  (* ram_style = "block" *) logic signed [DW-1:0] s_coef [0:S_LEN-1];
  logic ya_we, sa_we;
  logic [AW-1:0] ya_addr, sa_addr;
  logic signed [DW-1:0] ya_din, sa_din;
  logic signed [DW-1:0] ya_dout, sa_dout;

  always_ff @(posedge clk) begin
    if (ya_we) begin y_hist[ya_addr] <= ya_din; ya_dout <= ya_din; end
    else            ya_dout <= y_hist[ya_addr];
  end
  always_ff @(posedge clk) begin
    if (sa_we) begin s_coef[sa_addr] <= sa_din; sa_dout <= sa_din; end
    else            sa_dout <= s_coef[sa_addr];
  end

  always_comb begin
    ya_we = 1'b0; ya_addr = '0; ya_din = '0;
    sa_we = 1'b0; sa_addr = '0; sa_din = '0;

    case (fst)
      CLR: begin
        ya_we = 1'b1; ya_addr = clr_idx; ya_din = '0;
        sa_we = 1'b1; sa_addr = clr_idx; sa_din = '0;
      end
      IDLE: begin
        if (y_valid_in) begin
          ya_we = 1'b1; ya_addr = y_wr_ptr; ya_din = y_in;
        end
        if (coef_load) begin
          sa_we = 1'b1; sa_addr = coef_load_addr; sa_din = coef_load_data;
        end
      end
      DOT: begin
        if (idx < S_LEN) begin
          addr_int = mod_addr(y_wr_ptr, int'(idx), S_LEN);
          ya_addr = addr_int[AW-1:0];
          idx_tap = int'(idx);
          sa_addr = idx_tap[AW-1:0];
        end
      end
      default: ;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fst <= CLR;
      clr_idx <= '0;
      y_wr_ptr <= '0;
      e_valid_out <= 1'b0;
    end else begin
      e_valid_out <= 1'b0;

      case (fst)
        CLR: begin
          if (clr_idx == S_LEN - 1) begin
            clr_idx <= '0;
            fst <= IDLE;
          end else clr_idx <= clr_idx + 1'b1;
        end

        IDLE: begin
          if (y_valid_in) begin
            y_wr_ptr <= (y_wr_ptr + 1'b1) % S_LEN;
            d_reg <= d_in;
            idx <= 0;
            acc <= 0;
            fst <= DOT;
          end
        end

        // 1-wide pipelined dot product, re-timed for the registered-read
        // BRAM ports above: ya_dout/sa_dout become valid one cycle after
        // their address is presented (used directly as the multiply
        // operands, no extra register), and mac_raw registers the product
        // one more cycle after that -- one cycle of extra drain vs. the
        // original zero-latency version, hence idx>=2 (not >=1) and
        // idx==S_LEN+1 (not ==S_LEN).
        DOT: begin
          term = (idx >= 2) ? $signed(sat24(mac_raw >>> 23)) : 64'sd0;
          acc <= acc + term;

          if (idx == S_LEN + 1) begin
            e_out <= sat24($signed(d_reg) - sat24(acc + term));
            e_valid_out <= 1'b1;
            fst <= IDLE;
          end else idx <= idx + 1'b1;
        end
        default: ;
      endcase

      mac_raw <= sa_dout * ya_dout;
    end
  end

endmodule
