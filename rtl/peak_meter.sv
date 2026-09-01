`timescale 1ns/1ps
// Phase 5: free-running peak |sample| tracker. Resets with its own rst_n
// (in fpga_top.sv, tied to audio_active_rst_n, which itself follows
// AUDIO_ENABLE) rather than a separate clear pulse -- toggling
// AUDIO_ENABLE off/on is already the mechanism software uses to reset the
// audio-domain state, so reusing it here avoids a second, tricky-direction
// (pl_clk -> audio_clk) clear-pulse CDC path for a diagnostic-only value.
module peak_meter #(
  parameter int DW = 24
) (
  input  logic clk,
  input  logic rst_n,
  input  logic signed [DW-1:0] sample_in,
  input  logic sample_valid,
  output logic [DW-1:0] peak_q23
);
  logic [DW-1:0] mag;
  assign mag = sample_in[DW-1] ? (~sample_in + 1'b1) : sample_in;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) peak_q23 <= '0;
    else if (sample_valid && mag > peak_q23) peak_q23 <= mag;
  end
endmodule
