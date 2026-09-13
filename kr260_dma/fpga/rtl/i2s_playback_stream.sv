`timescale 1ns/1ps
// AXI-DMA to I2S playback bridge. Each AXI beat carries one stereo frame in
// two 32-bit slots: bits [23:0] are left and bits [55:32] are right. The
// frame FIFO crosses from
// pl_clk to audio_clk; an empty FIFO holds the last sample safely.
module i2s_playback_stream #(
  parameter int DW = 24
) (
  input logic clk, input logic rst_n, input logic enable,
  input logic [63:0] s_tdata, input logic s_tvalid, output logic s_tready,
  input logic audio_clk, input logic audio_rst_n, input logic frame_tick,
  output logic signed [DW-1:0] sample_left,
  output logic signed [DW-1:0] sample_right,
  output logic sample_valid, output logic fifo_overflow,
  output logic fifo_underflow
);
  logic fifo_full, fifo_empty, fifo_rd_en, fifo_rd_valid;
  logic [2*DW-1:0] fifo_rd_data;
  logic [2*DW-1:0] fifo_wr_data;
  logic signed [DW-1:0] held_left, held_right;
  // Tracks a fetch already issued but not yet landed (fifo_rd_valid pulses
  // one cycle after fifo_rd_en). Without this, the startup read-ahead below
  // re-triggers on the cycle between issuing the first fetch and
  // sample_valid finally rising (sample_valid lags fifo_rd_valid by one
  // cycle), popping a second entry before the first was ever observed and
  // silently dropping the stream's first sample.
  logic rd_pending;

  assign fifo_wr_data = {s_tdata[32+DW-1:32], s_tdata[DW-1:0]};
  assign s_tready = enable && !fifo_full;
  audio_cdc_fifo #(.WIDTH(2*DW), .DEPTH_LOG2(4)) playback_fifo (
    .wr_clk(clk), .wr_rst_n(rst_n), .wr_data(fifo_wr_data),
    .wr_en(s_tvalid && s_tready), .wr_full(fifo_full),
    .wr_overflow(fifo_overflow), .rd_clk(audio_clk), .rd_rst_n(audio_rst_n),
    .rd_data(fifo_rd_data), .rd_valid(fifo_rd_valid), .rd_en(fifo_rd_en),
    .rd_empty(fifo_empty), .rd_underflow()
  );

  // Read ahead at startup and once per stereo boundary. FIFO reads are
  // registered, so a fetched sample is used from the following frame.
  assign fifo_rd_en = !fifo_empty && !rd_pending && (!sample_valid || frame_tick);
  // A started stream with no queued frame at a stereo boundary repeats the
  // last sample. Report that starvation even though the FIFO pop itself is
  // gated to avoid generating an invalid read.
  assign fifo_underflow = sample_valid && frame_tick && fifo_empty;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      held_left <= '0; held_right <= '0; sample_valid <= 1'b0; rd_pending <= 1'b0;
    end else begin
      if (fifo_rd_valid) begin
        held_left <= fifo_rd_data[DW-1:0];
        held_right <= fifo_rd_data[2*DW-1:DW];
        sample_valid <= 1'b1;
        rd_pending <= 1'b0;
      end
      // Ordered after the fifo_rd_valid block so a fetch issued the same
      // cycle a previous one lands correctly leaves rd_pending set.
      if (fifo_rd_en) rd_pending <= 1'b1;
    end
  end
  assign sample_left = held_left;
  assign sample_right = held_right;
endmodule
