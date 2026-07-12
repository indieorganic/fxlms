`timescale 1ns/1ps
import fxlms_online_path_id_pkg::*;

// -----------------------------------------------------------------------------
// 48 kHz-capable secondary-path online NLMS identifier
//
// Key updates vs the 8 kHz-oriented version:
//   - SAMPLE_RATE_HZ parameter added, default 48 kHz
//   - PATH_LEN default scales from the original 250 taps @ 8 kHz
//     to preserve the same real-time impulse-response span
//   - compile-time throughput check based on clock rate and serial MAC schedule
//
// Notes:
//   - The arithmetic itself is sample-rate agnostic.
//   - The real requirement for 48 kHz is enough system-clock headroom:
//         cycles_per_sample = 2*PATH_LEN + 4
//         min_clk_hz        = SAMPLE_RATE_HZ * cycles_per_sample
//   - With the default 48 kHz configuration:
//         PATH_LEN          = 1500
//         cycles/sample     = 3004
//         min clk           = 144.192 MHz
//   - So for a single-issue serial architecture, use CLK_RATE_HZ >= 145 MHz
//     or reduce PATH_LEN / parallelize the MAC.
// -----------------------------------------------------------------------------
module fxlms_secondary_id_nlms_48k #(
  parameter int DATA_W         = 24,
  parameter int COEF_W         = 24,
  parameter int ACC_W          = 64,
  parameter int BASE_RATE_HZ   = 8000,
  parameter int SAMPLE_RATE_HZ = 48000,
  parameter int BASE_PATH_LEN  = 250,
  parameter int PATH_LEN       = ((BASE_PATH_LEN * SAMPLE_RATE_HZ) / BASE_RATE_HZ),
  parameter int EPSILON        = 24'd64,
  parameter int PWR_SHIFT      = 23,
  parameter int CLK_RATE_HZ    = 150_000_000
) (
  input  logic                         clk,
  input  logic                         rst_n,
  input  logic                         sample_ce,
  input  logic                         id_enable,
  input  logic                         coef_clear,
  input  logic signed [DATA_W-1:0]     u_in,
  input  logic signed [DATA_W-1:0]     z_mic_in,
  input  logic signed [DATA_W-1:0]     mu_id_q23,
  output logic signed [DATA_W-1:0]     z_hat_out,
  output logic signed [DATA_W-1:0]     e_id_out,
  output logic                         sample_done,
  output logic signed [COEF_W-1:0]     shat_dbg_0,
  output logic signed [COEF_W-1:0]     shat_dbg_1,
  output logic signed [COEF_W-1:0]     shat_dbg_2,
  output logic signed [COEF_W-1:0]     shat_dbg_3
);

  localparam int CYCLES_PER_SAMPLE = (2 * PATH_LEN) + 4;
  localparam int MIN_CLK_HZ        = SAMPLE_RATE_HZ * CYCLES_PER_SAMPLE;

  typedef enum logic [2:0] { ST_IDLE, ST_DOT, ST_ERR, ST_PWR, ST_UPD, ST_DONE } state_t;

  state_t state;
  logic signed [DATA_W-1:0] u_hist [0:PATH_LEN-1];
  logic signed [COEF_W-1:0] shat   [0:PATH_LEN-1];

  integer i;
  logic [$clog2(PATH_LEN):0] idx;
  logic signed [ACC_W-1:0] dot_acc;
  logic signed [ACC_W-1:0] pwr_acc;
  logic signed [DATA_W-1:0] z_hat_q;
  logic signed [DATA_W-1:0] e_id_q;
  logic signed [ACC_W-1:0] norm_gain_q23;

  logic signed [ACC_W-1:0] prod_full;
  logic signed [ACC_W-1:0] prod_q23;
  logic signed [ACC_W-1:0] pwr_next;
  logic signed [ACC_W-1:0] upd_term;
  logic signed [ACC_W-1:0] mu_num;

  assign z_hat_out   = z_hat_q;
  assign e_id_out    = e_id_q;
  assign shat_dbg_0  = shat[0];
  assign shat_dbg_1  = shat[1];
  assign shat_dbg_2  = shat[2];
  assign shat_dbg_3  = shat[3];

`ifndef SYNTHESIS
  initial begin
    if (CLK_RATE_HZ < MIN_CLK_HZ) begin
      $warning("fxlms_secondary_id_nlms_48k: CLK_RATE_HZ=%0d is below MIN_CLK_HZ=%0d for SAMPLE_RATE_HZ=%0d, PATH_LEN=%0d. Consider higher clk or more parallelism.",
               CLK_RATE_HZ, MIN_CLK_HZ, SAMPLE_RATE_HZ, PATH_LEN);
    end else begin
      $display("fxlms_secondary_id_nlms_48k: SAMPLE_RATE_HZ=%0d PATH_LEN=%0d cycles/sample=%0d CLK_RATE_HZ=%0d",
               SAMPLE_RATE_HZ, PATH_LEN, CYCLES_PER_SAMPLE, CLK_RATE_HZ);
    end
  end
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (i = 0; i < PATH_LEN; i++) begin
        u_hist[i] <= '0;
        shat[i]   <= '0;
      end
      state         <= ST_IDLE;
      idx           <= '0;
      dot_acc       <= '0;
      pwr_acc       <= '0;
      z_hat_q       <= '0;
      e_id_q        <= '0;
      norm_gain_q23 <= '0;
      sample_done   <= 1'b0;
    end else begin
      sample_done <= 1'b0;
      if (coef_clear) begin
        for (i = 0; i < PATH_LEN; i++) shat[i] <= '0;
      end

      case (state)
        ST_IDLE: begin
          if (sample_ce) begin
            for (i = PATH_LEN-1; i > 0; i--) u_hist[i] <= u_hist[i-1];
            u_hist[0] <= u_in;
            idx       <= '0;
            dot_acc   <= '0;
            state     <= ST_DOT;
          end
        end

        ST_DOT: begin
          prod_full = $signed(shat[idx]) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> 23);
          dot_acc   <= dot_acc + prod_q23;
          if (idx == PATH_LEN-1) begin
            state <= ST_ERR;
          end
          idx <= idx + 1'b1;
        end

        ST_ERR: begin
          z_hat_q <= sat24(dot_acc);
          e_id_q  <= sat24($signed(z_mic_in) - $signed(sat24(dot_acc)));
          idx     <= '0;
          pwr_acc <= EPSILON;
          state   <= ST_PWR;
        end

        ST_PWR: begin
          prod_full = $signed(u_hist[idx]) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> PWR_SHIFT);
          pwr_next  = pwr_acc + prod_q23;
          pwr_acc   <= pwr_next;
          if (idx == PATH_LEN-1) begin
            if (pwr_next != 0) begin
              mu_num        = $signed(mu_id_q23) <<< 23;
              norm_gain_q23 <= mu_num / $signed(pwr_next);
            end else begin
              norm_gain_q23 <= '0;
            end
            idx   <= '0;
            state <= id_enable ? ST_UPD : ST_DONE;
          end else begin
            idx <= idx + 1'b1;
          end
        end

        ST_UPD: begin
          prod_full = $signed(e_id_q) * $signed(u_hist[idx]);
          prod_q23  = (prod_full >>> 23);
          upd_term  = ($signed(norm_gain_q23) * $signed(prod_q23)) >>> 23;
          shat[idx] <= satcoef($signed(shat[idx]) + upd_term);
          if (idx == PATH_LEN-1) state <= ST_DONE;
          idx <= idx + 1'b1;
        end

        ST_DONE: begin
          sample_done <= 1'b1;
          state <= ST_IDLE;
        end

        default: state <= ST_IDLE;
      endcase
    end
  end

endmodule
