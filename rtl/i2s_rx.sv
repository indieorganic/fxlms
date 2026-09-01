`timescale 1ns/1ps
// Phase 5: I2S ADC deserializer, entirely in the audio_clk domain (driven
// by audio_clk_gen.sv's bclk_rise_en/bit_pos/lrclk, not by re-clocking off
// the physical bclk pin -- bclk is itself just audio_clk divided down, so
// there is no real second clock domain here, only enable-qualified logic
// on one clock, same idiom as the rest of this project's FSMs).
//
// sdata is the one genuinely asynchronous external input (the ADC's
// serial data pin) -- it is only asynchronous in the sense that it's
// driven by another chip's output stage, not because it runs on an
// unrelated clock (the codec is slaved to our own bclk/lrclk), so a plain
// 2-flop synchronizer is standard, sufficient practice here.
module i2s_rx #(
  parameter int DW = 24
) (
  input  logic audio_clk,
  input  logic audio_rst_n,

  input  logic lrclk,
  input  logic bclk_rise_en,
  input  logic [4:0] bit_pos,
  input  logic sdata,

  output logic signed [DW-1:0] adc_left_q23,
  output logic signed [DW-1:0] adc_right_q23,
  // One-cycle pulse, audio_clk domain, once per LRCLK period once both
  // channels of the frame have been captured.
  output logic frame_valid
);
  logic sdata_sync1, sdata_sync2;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      sdata_sync1 <= 1'b0;
      sdata_sync2 <= 1'b0;
    end else begin
      sdata_sync1 <= sdata;
      sdata_sync2 <= sdata_sync1;
    end
  end

  logic [DW-1:0] shift_left, shift_right;
  logic lrclk_d;

  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      shift_left <= '0;
      shift_right <= '0;
      adc_left_q23 <= '0;
      adc_right_q23 <= '0;
      frame_valid <= 1'b0;
      lrclk_d <= 1'b0;
    end else begin
      frame_valid <= 1'b0;
      lrclk_d <= lrclk;

      // Latch the just-completed channel's shift register at the LRCLK
      // edge that ends it -- by then every real data bit (bit_pos 1..DW)
      // for that half has long since been shifted in (the earliest
      // possible edge is at bit_pos==0 of the NEXT half, at least one full
      // BCLK period after the last real bit).
      if (lrclk && !lrclk_d) begin
        adc_left_q23 <= $signed(shift_left);
      end else if (!lrclk && lrclk_d) begin
        adc_right_q23 <= $signed(shift_right);
        frame_valid <= 1'b1;
      end

      if (bclk_rise_en && bit_pos >= 1 && bit_pos <= DW) begin
        if (!lrclk) shift_left  <= {shift_left[DW-2:0],  sdata_sync2};
        else        shift_right <= {shift_right[DW-2:0], sdata_sync2};
      end
    end
  end
endmodule
