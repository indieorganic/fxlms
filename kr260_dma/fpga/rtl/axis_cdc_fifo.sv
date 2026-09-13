`timescale 1ns/1ps
// AXI4-Stream-compliant wrapper around audio_cdc_fifo.sv's Gray-coded
// async FIFO, crossing one demuxed MCDMA channel (pl_clk, ~100MHz) into
// the i2s2_axis_engine.sv instance that consumes it (axis_clk/mclk,
// ~12.288MHz). Standard async-FIFO-to-AXI4-Stream adapter: the read side
// holds each popped word as TVALID until TREADY, using the same
// rd_pending race-avoidance flop already established elsewhere in this
// codebase (see fxlms/rtl/i2s_playback_stream.sv's header comment for why
// it's needed -- without it, a fetch already issued but not yet landed
// gets re-issued a second time before the first is observed).
module axis_cdc_fifo #(
  parameter int WIDTH = 32
) (
  input  wire             wr_clk,
  input  wire             wr_rst_n,
  input  wire [WIDTH-1:0] s_axis_tdata,
  input  wire             s_axis_tlast,
  input  wire             s_axis_tvalid,
  output wire             s_axis_tready,

  input  wire             rd_clk,
  input  wire             rd_rst_n,
  output reg  [WIDTH-1:0] m_axis_tdata,
  output reg              m_axis_tlast,
  output reg              m_axis_tvalid,
  input  wire             m_axis_tready
);
  wire fifo_full, fifo_empty, fifo_rd_en, fifo_rd_valid;
  wire [WIDTH:0] fifo_rd_data;
  reg rd_pending;

  assign s_axis_tready = !fifo_full;

  audio_cdc_fifo #(.WIDTH(WIDTH+1), .DEPTH_LOG2(4)) fifo (
    .wr_clk(wr_clk), .wr_rst_n(wr_rst_n),
    .wr_data({s_axis_tlast, s_axis_tdata}), .wr_en(s_axis_tvalid && s_axis_tready),
    .wr_full(fifo_full), .wr_overflow(),
    .rd_clk(rd_clk), .rd_rst_n(rd_rst_n),
    .rd_data(fifo_rd_data), .rd_valid(fifo_rd_valid), .rd_en(fifo_rd_en),
    .rd_empty(fifo_empty), .rd_underflow()
  );

  assign fifo_rd_en = !fifo_empty && !rd_pending && (!m_axis_tvalid || m_axis_tready);

  always @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
      m_axis_tdata <= '0; m_axis_tlast <= 1'b0; m_axis_tvalid <= 1'b0; rd_pending <= 1'b0;
    end else begin
      if (fifo_rd_valid) begin
        m_axis_tdata  <= fifo_rd_data[WIDTH-1:0];
        m_axis_tlast  <= fifo_rd_data[WIDTH];
        m_axis_tvalid <= 1'b1;
        rd_pending    <= 1'b0;
      end else if (m_axis_tvalid && m_axis_tready) begin
        m_axis_tvalid <= 1'b0;
      end
      if (fifo_rd_en) rd_pending <= 1'b1;
    end
  end
endmodule
