`timescale 1ns/1ps
// Phase 5: Clocking Wizard wrapper driven by the 80MHz PL clock. This is a
// synthesis-only black box; Xcelium uses the matching behavioral model in
// tb/phase5/phase5_ps_clock_bfm.sv.
//
// One clk_wiz_0 instance supplies both audio domains:
//   clk_out1 -> audio_clk_rx = 24.73684MHz -> RX LRCLK = 24.15707kHz
//   clk_out2 -> audio_clk_tx = 49.47368MHz -> TX LRCLK = 48.31414kHz
// Both outputs come from the same MMCM configuration, so their frequency
// ratio is exactly 2:1. audio_dac_cdc_upsample.sv relies on this ratio to
// hold each RX playback/loopback sample for two TX frames. The absolute
// LRCLKs are approximately 0.654% above nominal 24/48kHz and must remain
// within the connected codec's supported sampling-rate tolerance.
module audio_mmcm (
  input  logic pl_clk,
  input  logic pl_resetn,
  output logic audio_clk_rx,
  output logic audio_clk_tx,
  output logic locked
);



clk_wiz_0 clk_wiz_0_inst
  (
  // Clock out ports
    .clk_out1(audio_clk_rx),
    .clk_out2(audio_clk_tx),
  // Status and control signals
    .resetn(pl_resetn),
    .locked(locked),
  // Clock in ports
    .clk_in1(pl_clk)
  );




endmodule
