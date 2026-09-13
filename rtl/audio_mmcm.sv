`timescale 1ns/1ps
// Phase 5: Clocking Wizard wrapper driven by the ZU15MINI X6 100MHz
// differential PL oscillator (PL_CLK_P/N). This is a
// synthesis-only black box; Xcelium uses the matching behavioral model in
// tb/phase5/phase5_ps_clock_bfm.sv.
//
// One clk_wiz_0 instance supplies both audio domains:
//   clk_out1 -> audio_clk_rx = ~24.57265MHz -> RX LRCLK = ~23.9967kHz
//   clk_out2 -> audio_clk_tx = ~49.14530MHz -> TX LRCLK = ~47.9935kHz
// Both outputs come from the same MMCM configuration, so their frequency
// ratio is exactly 2:1. audio_dac_cdc_upsample.sv relies on this ratio to
// hold each RX playback/loopback sample for two TX frames. The absolute
// outputs are generated with the integer 100MHz configuration selected in
// clk_wiz_0.xci (M=115, D=13, O={52,26}); the exact 2:1 ratio is retained.
module audio_mmcm (
  input  logic audio_ref_clk,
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
    .clk_in1(audio_ref_clk)
  );




endmodule
