`timescale 1ns/1ps
// Crosses the DAC-domain sample pair from the RX audio_clk domain (~24kHz
// frame rate) into the independent TX audio_clk_tx domain (~48kHz frame
// rate) via audio_cdc_fifo, using the exact same "read ahead at startup and
// once per stereo boundary, hold on empty" pattern as i2s_playback_stream.sv
// (including its rd_pending race-avoidance flop -- see that file's header
// comment for why it's needed). Because the write side only pushes once per
// RX frame while the read side pops once per TX frame, and the TX frame
// rate is exactly 2x the RX frame rate, this naturally produces a 2x
// zero-order-hold upsample: each RX sample is read back out and held across
// two TX frame periods, with no explicit phase counter required.
module audio_dac_cdc_upsample #(
  parameter int DW = 24
) (
  input  logic wr_clk, input logic wr_rst_n,
  input  logic signed [DW-1:0] wr_left, input logic signed [DW-1:0] wr_right,
  input  logic wr_valid,

  input  logic rd_clk, input logic rd_rst_n, input logic frame_tick,
  output logic signed [DW-1:0] rd_left, output logic signed [DW-1:0] rd_right,
  output logic fifo_overflow, output logic fifo_underflow
);
  logic fifo_full, fifo_empty, fifo_rd_en, fifo_rd_valid, sample_valid;
  logic [2*DW-1:0] fifo_rd_data, fifo_wr_data;
  logic rd_pending;

  assign fifo_wr_data = {wr_right, wr_left};
  audio_cdc_fifo #(.WIDTH(2*DW), .DEPTH_LOG2(2)) upsample_fifo (
    .wr_clk(wr_clk), .wr_rst_n(wr_rst_n), .wr_data(fifo_wr_data),
    .wr_en(wr_valid), .wr_full(fifo_full), .wr_overflow(fifo_overflow),
    .rd_clk(rd_clk), .rd_rst_n(rd_rst_n), .rd_data(fifo_rd_data),
    .rd_valid(fifo_rd_valid), .rd_en(fifo_rd_en), .rd_empty(fifo_empty),
    .rd_underflow()
  );

  assign fifo_rd_en = !fifo_empty && !rd_pending && (!sample_valid || frame_tick);
  // Unlike i2s_playback_stream.sv (where an empty FIFO at a frame boundary
  // always means real starvation, since DMA is expected to keep pace 1:1),
  // here the FIFO is *expected* to be empty at exactly every other
  // frame_tick by design -- that is the 2x hold itself, not a fault. Only
  // flag a genuine underflow when TWO consecutive frame_ticks both find it
  // empty, i.e. an entire RX write period was missed.
  logic prev_tick_empty;
  always_ff @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) prev_tick_empty <= 1'b0;
    else if (frame_tick) prev_tick_empty <= fifo_empty;
  end
  assign fifo_underflow = sample_valid && frame_tick && fifo_empty && prev_tick_empty;

  always_ff @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
      rd_left <= '0; rd_right <= '0; sample_valid <= 1'b0; rd_pending <= 1'b0;
    end else begin
      if (fifo_rd_valid) begin
        rd_left  <= fifo_rd_data[DW-1:0];
        rd_right <= fifo_rd_data[2*DW-1:DW];
        sample_valid <= 1'b1;
        rd_pending <= 1'b0;
      end
      // Ordered after the fifo_rd_valid block so a fetch issued the same
      // cycle a previous one lands correctly leaves rd_pending set.
      if (fifo_rd_en) rd_pending <= 1'b1;
    end
  end
endmodule
