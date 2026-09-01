`timescale 1ns/1ps
// Phase 5: I2S DAC serializer, entirely in the audio_clk domain (see
// i2s_rx.sv's header comment for why bclk_fall_en/bit_pos being derived
// from audio_clk_gen's single master counter means there is no real
// second clock domain here).
module i2s_tx #(
  parameter int DW = 24
) (
  input  logic audio_clk,
  input  logic audio_rst_n,

  input  logic lrclk,
  input  logic bclk_fall_en,
  input  logic [4:0] bit_pos,

  input  logic signed [DW-1:0] dac_left_q23,
  input  logic signed [DW-1:0] dac_right_q23,

  output logic sdata
);
  logic [DW-1:0] shift_left_latched, shift_right_latched;
  logic lrclk_d;

  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      shift_left_latched <= '0;
      shift_right_latched <= '0;
      sdata <= 1'b0;
      lrclk_d <= 1'b0;
    end else begin
      lrclk_d <= lrclk;

      // Latch each half's value to transmit right as that half begins, so
      // the whole half shifts out a stable value regardless of when the
      // caller updates dac_left_q23/dac_right_q23 -- the same "don't
      // require an input to hold stable mid-transaction" discipline used
      // throughout this project (e.g. fxlms_replay_stream latching err_in
      // once per sample instead of trusting it to stay put).
      if (lrclk && !lrclk_d) begin
        shift_right_latched <= dac_right_q23;
      end else if (!lrclk && lrclk_d) begin
        shift_left_latched <= dac_left_q23;
      end

      if (bclk_fall_en) begin
        if (bit_pos >= 1 && bit_pos <= DW) begin
          sdata <= !lrclk ? shift_left_latched[DW-bit_pos] : shift_right_latched[DW-bit_pos];
        end else begin
          // The one-BCLK post-LRCLK delay bit, and the trailing
          // zero-padding bits past the 24-bit sample, both transmit 0.
          sdata <= 1'b0;
        end
      end
    end
  end
endmodule
