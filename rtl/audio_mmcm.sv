`timescale 1ns/1ps
// Phase 5: MMCM wrapper generating the 24.576MHz audio_clk source from
// pl_clk (80MHz), per docs/phase5_i2s_codec_plan.md's "Audio master clock
// generation" section. This is a synthesis-only black box, the same
// status as fpga_top.sv's `design_1` (the Vivado-generated PS block) --
// no behavioral MMCME4_ADV simulation model is available in this
// project's Xcelium-based flow, so this module is checked only by
// elaboration (see docs/phase5_i2s_codec_plan.md's verification section),
// not simulated. Everything downstream of audio_clk (audio_clk_gen.sv,
// i2s_rx.sv, i2s_tx.sv, audio_cdc_fifo.sv, fxlms_live_stream.sv,
// audio_output_stage.sv) is fully hand-written RTL and has been verified
// in Xcelium against a behavioral clock generator standing in for this
// module's output.
//
// TODO before synthesis: instantiate the actual MMCME4_ADV primitive (or
// a Vivado Clocking Wizard IP core) here, confirm its generated-frequency
// error is acceptable for the CS5343/CS4344 codecs' tolerance, and update
// this module's body accordingly -- this file currently only defines the
// port list needed for fpga_top.sv integration and elaboration checking.
module audio_mmcm (
  input  logic pl_clk,
  input  logic pl_resetn,
  output logic audio_clk,
  output logic locked
);



clk_wiz_0 clk_wiz_inst
  (
  // Clock out ports  
    .clk_out1(audio_clk),
  // Status and control signals               
    .resetn(pl_resetn), 
    .locked(locked),
  // Clock in ports
    .clk_in1(pl_clk)
  );



endmodule
