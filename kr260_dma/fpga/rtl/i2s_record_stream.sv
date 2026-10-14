`timescale 1ns/1ps
// Raw stereo ADC capture. Legacy users retain one-frame packets. The combined
// design uses 256-frame packets, a 4096-frame FIFO and a finite ADC-domain
// capture limit. The final partial packet carries TLAST too. Hardware stops
// accepting frames at the requested boundary, independently of PS scheduling.
// Program frame_limit while disabled and hold it stable through capture.
module i2s_record_stream #(
  parameter int DW = 24,
  parameter int PACKET_FRAMES = 1,
  parameter int FIFO_DEPTH_LOG2 = 4,
  parameter bit FINITE_CAPTURE = 0
) (
  input logic audio_clk, input logic audio_rst_n,
  input logic signed [DW-1:0] sample_left,
  input logic signed [DW-1:0] sample_right,
  input logic sample_valid,
  input logic anc_active,

  input logic clk, input logic rst_n, input logic enable,
  input logic [31:0] frame_limit,
  output logic [63:0] m_tdata, output logic m_tvalid, input logic m_tready,
  output logic m_tlast,

  // fifo_underflow is always 0: unlike i2s_playback_stream.sv/
  // audio_dac_cdc_upsample.sv, this consumer has no periodic frame_tick
  // reference to check against (it's a plain AXI4-Stream pull, paced by
  // whatever rate software issues S2MM transfers at) -- fifo_rd_en is
  // already gated by !fifo_empty below, so audio_cdc_fifo's own
  // rd_underflow (rd_en && rd_empty) could never fire, and "software
  // occasionally finds no frame queued yet" is normal idle behavior here,
  // not a fault, the same way it would be for any polled producer/consumer
  // pair with no shared clock.
  output logic fifo_overflow, output logic fifo_underflow
);
  logic fifo_full, fifo_empty, fifo_rd_valid;
  logic [2*DW+1:0] fifo_wr_data, fifo_rd_data;
  logic [31:0] limit_a1, limit_a2, frames_seen;
  localparam int PACKET_W = (PACKET_FRAMES > 1) ? $clog2(PACKET_FRAMES) : 1;
  logic [PACKET_W-1:0] packet_index;
  logic enable_a1, enable_a2;
  wire capture_open = enable_a2 && (!FINITE_CAPTURE || frames_seen < limit_a2);
  wire capture_last = FINITE_CAPTURE && (frames_seen == limit_a2 - 1);
  wire packet_last = (packet_index == PACKET_FRAMES - 1) || capture_last;
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin
      enable_a1 <= 1'b0;
      enable_a2 <= 1'b0;
      limit_a1 <= 0; limit_a2 <= 0;
    end else begin
      enable_a1 <= enable;
      enable_a2 <= enable_a1;
      limit_a1 <= frame_limit; limit_a2 <= limit_a1;
    end
  end

  // Count ADC frame boundaries (including dropped frames). An overflow makes
  // the capture invalid, never silently extends its physical time window.
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if (!audio_rst_n) begin frames_seen <= 0; packet_index <= 0; end
    else if (!enable_a2) begin frames_seen <= 0; packet_index <= 0; end
    else if (sample_valid && capture_open) begin
      frames_seen <= frames_seen + 1;
      if (packet_last) packet_index <= 0;
      else packet_index <= packet_index + 1'b1;
    end
  end

  // rd_pending guards against exactly the race i2s_playback_stream.sv's own
  // header comment describes: fifo_rd_valid (and therefore m_tvalid) lags
  // fifo_rd_en by one cycle, so without this flop fifo_rd_en would fire a
  // second time on that in-between cycle (m_tvalid still reads 0) and pop a
  // second entry before the first was ever presented, silently dropping the
  // stream's first sample.
  logic rd_pending;
  assign fifo_underflow = 1'b0;
  assign fifo_wr_data = {packet_last, anc_active, sample_right, sample_left};
  wire fifo_rd_en = enable && !fifo_empty && !rd_pending && (!m_tvalid || m_tready);
  // This bridge only consumes rd_data when rd_valid, so its RAM read
  // register need not reset. This permits block RAM for the deep REC2 FIFO.
  audio_cdc_fifo #(.WIDTH(2*DW+2), .DEPTH_LOG2(FIFO_DEPTH_LOG2), .RESET_READ_DATA(0)) record_fifo (
    .wr_clk(audio_clk), .wr_rst_n(audio_rst_n), .wr_data(fifo_wr_data),
    .wr_en(sample_valid && capture_open), .wr_full(fifo_full), .wr_overflow(fifo_overflow),
    .rd_clk(clk), .rd_rst_n(rst_n), .rd_data(fifo_rd_data),
    .rd_valid(fifo_rd_valid), .rd_en(fifo_rd_en), .rd_empty(fifo_empty),
    .rd_underflow()
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      m_tdata  <= '0;
      m_tvalid <= 1'b0;
      m_tlast  <= 1'b0;
      rd_pending <= 1'b0;
    end else begin
      if (m_tvalid && m_tready) m_tvalid <= 1'b0;
      if (fifo_rd_valid) begin
        // Bit 24 tags ANC-on frames. WAV record ignores this padding bit.
        m_tdata  <= {8'b0, fifo_rd_data[2*DW-1:DW], 7'b0,
                     fifo_rd_data[2*DW], fifo_rd_data[DW-1:0]};
        m_tvalid <= 1'b1;
        m_tlast  <= fifo_rd_data[2*DW+1];
        rd_pending <= 1'b0;
      end
      // Ordered after the fifo_rd_valid block so a fetch issued the same
      // cycle a previous one lands correctly leaves rd_pending set.
      if (fifo_rd_en) rd_pending <= 1'b1;
    end
  end
endmodule
