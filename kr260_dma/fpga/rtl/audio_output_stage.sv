`timescale 1ns/1ps
// Phase 5: output gain/limiter/mute/ramp stage, audio_clk domain, sitting
// between fxlms_live_stream's y[n] and i2s_tx's dac_left/right inputs.
// Duplicates the mono FxLMS output to both DAC channels (the connection
// plan's "Duplicating the mono output to both DAC channels makes external
// output-cable selection unimportant").
//
// mute/force_mute are combinational on the final output mux, not folded
// into the registered per-sample update -- a fault (force_mute: clock
// unlock, FIFO overflow/underflow, FxLMS timeout, software watchdog) must
// force digital zero immediately, not wait for the next sample's
// y_in_valid pulse, per docs/phase5_i2s_codec_plan.md's "one force_mute
// OR-reduction input... so every fault source shares one enforcement
// point."
module audio_output_stage #(
  parameter int DW = 24
) (
  input  logic audio_clk,
  input  logic audio_rst_n,

  input  logic signed [DW-1:0] y_in,
  input  logic y_in_valid,

  input  logic signed [DW-1:0] gain_q23,
  input  logic [DW-1:0] limiter_threshold_q23,
  input  logic mute,
  input  logic force_mute,
  input  logic [7:0] gain_ramp_step,

  output logic signed [DW-1:0] dac_left_q23,
  output logic signed [DW-1:0] dac_right_q23,
  output logic saturated
);
  function automatic logic signed [DW-1:0] sat24(input logic signed [63:0] x);
    logic signed [63:0] maxv, minv;
    begin
      maxv = 64'sd8388607;
      minv = -64'sd8388608;
      if (x > maxv)      sat24 = maxv[DW-1:0];
      else if (x < minv) sat24 = minv[DW-1:0];
      else               sat24 = x[DW-1:0];
    end
  endfunction

  logic signed [DW-1:0] applied_gain;
  logic signed [DW-1:0] y_out_reg;
  logic signed [DW:0] ramp_step_s;
  logic signed [63:0] gain_mul;
  logic signed [DW-1:0] gained;
  logic signed [DW-1:0] limited;

  assign ramp_step_s = $signed({1'b0, gain_ramp_step});

  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      applied_gain <= '0;
      y_out_reg <= '0;
      saturated <= 1'b0;
    end else begin
      saturated <= 1'b0;
      if (y_in_valid) begin
        // Slew applied_gain toward the target by at most gain_ramp_step
        // per sample (per LRCLK period, not per audio_clk cycle).
        if (gain_ramp_step == 0) applied_gain <= gain_q23;
        else if (applied_gain < gain_q23) begin
          if ((gain_q23 - applied_gain) > ramp_step_s)
            applied_gain <= applied_gain + gain_ramp_step;
          else
            applied_gain <= gain_q23;
        end else if (applied_gain > gain_q23) begin
          if ((applied_gain - gain_q23) > ramp_step_s)
            applied_gain <= applied_gain - gain_ramp_step;
          else
            applied_gain <= gain_q23;
        end

        gain_mul = $signed(y_in) * applied_gain;
        gained = sat24(gain_mul >>> 23);

        if (gained > $signed({1'b0, limiter_threshold_q23})) begin
          limited = $signed({1'b0, limiter_threshold_q23});
          saturated <= 1'b1;
        end else if (gained < -$signed({1'b0, limiter_threshold_q23})) begin
          limited = -$signed({1'b0, limiter_threshold_q23});
          saturated <= 1'b1;
        end else begin
          limited = gained;
        end

        y_out_reg <= limited;
      end
      // Do not resurrect a pre-mute command when a new session unmutes.
      if (mute || force_mute) y_out_reg <= '0;
    end
  end

  assign dac_left_q23  = (mute || force_mute) ? '0 : y_out_reg;
  assign dac_right_q23 = dac_left_q23;
endmodule
