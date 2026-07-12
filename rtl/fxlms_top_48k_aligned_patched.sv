`timescale 1ns/1ps
import fxlms_pkg::*;

module fxlms_top_48k_aligned_patched #(
  parameter int BASE_RATE_HZ   = 8000,
  parameter int SAMPLE_RATE_HZ = 48000,
  parameter int BASE_CTRL_LEN  = 350,
  parameter int BASE_SHAT_LEN  = 250,
  parameter int CTRL_LEN = ((BASE_CTRL_LEN * SAMPLE_RATE_HZ) / BASE_RATE_HZ),
  parameter int SHAT_LEN = ((BASE_SHAT_LEN * SAMPLE_RATE_HZ) / BASE_RATE_HZ),
  parameter int S_LEN    = SHAT_LEN,
  parameter bit SIM_PLANT   = 1,
  parameter int CLK_RATE_HZ = 200_000_000
)(
  input  logic clk, rst_n,
  input  logic sample_in_valid,
  output logic sample_in_ready,
  input  q23_t x_in, d_in,
  output logic sample_out_valid,
  output q23_t y_out, xf_out, ysec_out, e_out,
  input  logic adapt_enable,
  input  q23_t mu_q23,
  input  logic coeff_we,
  input  logic [1:0] coeff_sel,
  input  logic [15:0] coeff_addr,
  input  q23_t coeff_wdata,
  output q23_t coeff_rdata,
  output logic [31:0] sample_count,
  output logic [3:0] state_dbg,
  output logic [15:0] tap_idx_dbg,
  output q23_t dbg_x_cur, dbg_xf_cur, dbg_w0, dbg_w1, dbg_w2, dbg_w3
);

  localparam int FIR_S_STAGES      = SIM_PLANT ? S_LEN : 0;
  localparam int CYCLES_PER_SAMPLE = 1 + CTRL_LEN + 1 + SHAT_LEN + 1 + FIR_S_STAGES + 1 + (CTRL_LEN + 1) + 1;
  localparam int MIN_CLK_HZ        = SAMPLE_RATE_HZ * CYCLES_PER_SAMPLE;

  typedef enum logic [3:0] { ST_IDLE=4'd0, ST_FIR_Y=4'd1, ST_FIR_XF=4'd2, ST_FIR_S=4'd3, ST_ERR=4'd4, ST_UPD=4'd5, ST_OUT=4'd6 } state_t;
  state_t state;

  q23_t w_mem[0:CTRL_LEN-1], shat_mem[0:SHAT_LEN-1], s_mem[0:S_LEN-1];
  q23_t x_hist[0:CTRL_LEN-1], xf_hist[0:CTRL_LEN-1], y_hist[0:S_LEN-1];
  q23_t x_reg, d_reg, y_reg, xf_reg, ysec_reg, e_reg, dw;
  logic signed [63:0] acc;
  integer i;
  logic [15:0] tap_idx;

  assign state_dbg = state; assign tap_idx_dbg = tap_idx; assign dbg_x_cur = x_reg; assign dbg_xf_cur = xf_reg;
  assign dbg_w0 = w_mem[0]; assign dbg_w1 = (CTRL_LEN > 1) ? w_mem[1] : '0; assign dbg_w2 = (CTRL_LEN > 2) ? w_mem[2] : '0; assign dbg_w3 = (CTRL_LEN > 3) ? w_mem[3] : '0;
  assign y_out = y_reg; assign xf_out = xf_reg; assign ysec_out = ysec_reg; assign e_out = e_reg;
  assign sample_out_valid = (state == ST_OUT); assign sample_in_ready = (state == ST_IDLE);

  always_comb begin
    coeff_rdata = '0;
    unique case (coeff_sel)
      2'd0: if (coeff_addr < CTRL_LEN) coeff_rdata = w_mem[coeff_addr];
      2'd1: if (coeff_addr < SHAT_LEN) coeff_rdata = shat_mem[coeff_addr];
      2'd2: if (coeff_addr < S_LEN) coeff_rdata = s_mem[coeff_addr];
      default: coeff_rdata = '0;
    endcase
  end

`ifndef SYNTHESIS
  initial begin
    $display("fxlms_top_48k_aligned_patched: SAMPLE_RATE_HZ=%0d CTRL_LEN=%0d SHAT_LEN=%0d S_LEN=%0d", SAMPLE_RATE_HZ, CTRL_LEN, SHAT_LEN, S_LEN);
    $display("fxlms_top_48k_aligned_patched: estimated cycles/sample=%0d minimum clk=%0d Hz", CYCLES_PER_SAMPLE, MIN_CLK_HZ);
    if (CLK_RATE_HZ < MIN_CLK_HZ) $warning("fxlms_top_48k_aligned_patched: CLK_RATE_HZ=%0d below MIN_CLK_HZ=%0d", CLK_RATE_HZ, MIN_CLK_HZ);
  end
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= ST_IDLE; tap_idx <= '0; x_reg <= '0; d_reg <= '0; y_reg <= '0; xf_reg <= '0; ysec_reg <= '0; e_reg <= '0; acc <= '0; sample_count <= '0;
      for (i=0;i<CTRL_LEN;i++) begin w_mem[i] <= '0; x_hist[i] <= '0; xf_hist[i] <= '0; end
      for (i=0;i<SHAT_LEN;i++) shat_mem[i] <= '0;
      for (i=0;i<S_LEN;i++) begin s_mem[i] <= '0; y_hist[i] <= '0; end
    end else begin
      if (coeff_we) begin
        unique case (coeff_sel)
          2'd0: if (coeff_addr < CTRL_LEN) w_mem[coeff_addr] <= coeff_wdata;
          2'd1: if (coeff_addr < SHAT_LEN) shat_mem[coeff_addr] <= coeff_wdata;
          2'd2: if (coeff_addr < S_LEN) s_mem[coeff_addr] <= coeff_wdata;
          default: ;
        endcase
      end
      unique case (state)
        ST_IDLE: begin
          if (sample_in_valid) begin
            x_reg <= x_in; d_reg <= d_in;
            for (i=CTRL_LEN-1;i>0;i--) x_hist[i] <= x_hist[i-1];
            x_hist[0] <= x_in;
            acc <= '0; tap_idx <= '0; state <= ST_FIR_Y;
          end
        end
        ST_FIR_Y: begin
          if (tap_idx < CTRL_LEN) begin
            acc <= acc + ($signed(w_mem[tap_idx]) * $signed(x_hist[tap_idx]));
            tap_idx <= tap_idx + 16'd1;
          end else begin
            y_reg <= sat24(acc >>> FRAC_W);
            if (SIM_PLANT) begin
              for (i=S_LEN-1;i>0;i--) y_hist[i] <= y_hist[i-1];
              y_hist[0] <= sat24(acc >>> FRAC_W);
            end
            acc <= '0; tap_idx <= '0; state <= ST_FIR_XF;
          end
        end
        ST_FIR_XF: begin
          if (tap_idx < SHAT_LEN) begin
            acc <= acc + ($signed(shat_mem[tap_idx]) * $signed(x_hist[tap_idx]));
            tap_idx <= tap_idx + 16'd1;
          end else begin
            xf_reg <= sat24(acc >>> FRAC_W);
            for (i=CTRL_LEN-1;i>0;i--) xf_hist[i] <= xf_hist[i-1];
            xf_hist[0] <= sat24(acc >>> FRAC_W);
            acc <= '0; tap_idx <= '0; state <= SIM_PLANT ? ST_FIR_S : ST_ERR;
          end
        end
        ST_FIR_S: begin
          if (tap_idx < S_LEN) begin
            acc <= acc + ($signed(s_mem[tap_idx]) * $signed(y_hist[tap_idx]));
            tap_idx <= tap_idx + 16'd1;
          end else begin
            ysec_reg <= sat24(acc >>> FRAC_W);
            acc <= '0; state <= ST_ERR;
          end
        end
        ST_ERR: begin
          e_reg <= sat24($signed(d_reg) - $signed(ysec_reg));
          tap_idx <= '0; state <= adapt_enable ? ST_UPD : ST_OUT;
        end
        ST_UPD: begin
          if (tap_idx < CTRL_LEN) begin
            dw = q23_mul3(mu_q23, e_reg, xf_hist[tap_idx]);
            w_mem[tap_idx] <= sat24($signed(w_mem[tap_idx]) + $signed(dw));
            tap_idx <= tap_idx + 16'd1;
          end else state <= ST_OUT;
        end
        ST_OUT: begin
          sample_count <= sample_count + 32'd1;
          state <= ST_IDLE;
        end
        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule
