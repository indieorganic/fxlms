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

  logic signed [DW-1:0] y_hist [0:S_LEN-1];
  logic signed [DW-1:0] s_coef [0:S_LEN-1];
  logic [$clog2(S_LEN)-1:0] y_wr_ptr;

  typedef enum logic [1:0] { IDLE, DOT } fst_t;
  fst_t fst;

  logic [$clog2(S_LEN):0] idx;
  logic signed [63:0] acc, term;
  logic signed [DW-1:0] d_reg;

  logic signed [DW-1:0] mac_a, mac_b;
  logic signed [63:0]   mac_raw;

  integer i, addr;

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

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fst <= IDLE;
      y_wr_ptr <= 0;
      e_valid_out <= 1'b0;
      for (i = 0; i < S_LEN; i++) begin
        y_hist[i] <= '0;
        s_coef[i] <= '0;
      end
    end else begin
      e_valid_out <= 1'b0;

      if (coef_load) s_coef[coef_load_addr] <= coef_load_data;

      case (fst)
        IDLE: begin
          if (y_valid_in) begin
            y_hist[y_wr_ptr] <= y_in;
            y_wr_ptr <= (y_wr_ptr + 1) % S_LEN;
            d_reg <= d_in;
            idx <= 0;
            acc <= 0;
            fst <= DOT;
          end
        end

        // 1-wide pipelined dot product, same shape as anc_fxlms_24k_bram's
        // ID_DOT/ANC_DOT: load tap idx's operands while idx<S_LEN,
        // accumulate tap idx-1's registered, per-term-saturated product
        // (mirroring mul_q23) while idx>=1. idx runs 0..S_LEN (one fill,
        // one drain cycle).
        DOT: begin
          if (idx < S_LEN) begin
            addr = mod_addr(y_wr_ptr, idx, S_LEN);
            mac_a = s_coef[idx];
            mac_b = y_hist[addr];
          end
          term = (idx >= 1) ? $signed(sat24(mac_raw >>> 23)) : 64'sd0;
          acc <= acc + term;

          if (idx == S_LEN) begin
            e_out <= sat24($signed(d_reg) - sat24(acc + term));
            e_valid_out <= 1'b1;
            fst <= IDLE;
          end else idx <= idx + 1;
        end
      endcase

      mac_raw <= mac_a * mac_b;
    end
  end

endmodule
