`timescale 1ns/1ps
// Phase 5: I2S clock/framing generator. Takes an audio_clk from audio_mmcm.sv
// (the RX clock is ~24.57265MHz and the TX clock is ~49.14530MHz, both
// produced from the X6 100MHz differential oscillator -- a separate module, since the
// MMCM primitive itself is a synthesis-only black box not meaningfully
// simulatable in this project's Xcelium-based flow, matching how
// fpga_top.sv already treats the Vivado-generated `design_1` block as a
// stub for elaboration-only checking) and derives everything else from one
// free-running 10-bit counter: MCLK (audio_clk/4), BCLK (audio_clk/16),
// LRCLK (audio_clk/1024 -- approximately 24kHz RX and 48kHz TX, matching
// docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section 6), plus the
// framing helpers i2s_rx.sv/i2s_tx.sv consume so neither has to
// reconstruct bit-position tracking independently -- one authoritative
// counter, not two duplicated ones that could drift out of agreement.
//
// bit_pos (0..31) is the position within the CURRENT LRCLK half (left or
// right channel's 32-bit slot). Per the connection plan's I2S framing
// (section 7): "The channel MSB begins one BCLK after the LRCK
// transition" -- bit_pos==0 is that one-BCLK delay (no real data);
// bit_pos 1..24 carry the 24-bit sample, MSB first (bit_pos=1 is the
// sample's bit 23, bit_pos=24 is bit 0); bit_pos 25..31 are the trailing
// zero-padding bits, left unused, as the connection plan section 6
// describes ("signed 24-bit sample left-aligned in the slot, followed by
// eight zero bits").
module audio_clk_gen (
  input  logic audio_clk,
  input  logic audio_rst_n,

  output logic mclk,
  output logic bclk,
  output logic lrclk,

  // Framing helpers for i2s_rx.sv/i2s_tx.sv, all in the audio_clk domain.
  output logic bclk_rise_en,
  output logic bclk_fall_en,
  output logic [4:0] bit_pos
);
  logic [9:0] ctr;

  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) ctr <= 10'd0;
    else ctr <= ctr + 10'd1;
  end

  assign mclk  = ctr[1];
  assign bclk  = ctr[3];
  assign lrclk = ctr[9];

  assign bclk_rise_en = (ctr[3:0] == 4'b1000);
  assign bclk_fall_en = (ctr[3:0] == 4'b0000);
  assign bit_pos = ctr[8:4];
endmodule
