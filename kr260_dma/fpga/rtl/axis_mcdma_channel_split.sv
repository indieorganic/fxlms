`timescale 1ns/1ps
// Splits AXI MCDMA's single combined M_AXIS_MM2S stream (2 channels
// multiplexed by TDEST, one 32-bit word = one interleaved 16-bit stereo
// frame, per audioplayer_c.c's 16-bit/2-channel WAV format) into the two
// per-channel, one-sample-per-beat streams i2s2_axis_engine.sv expects
// (see that file: tx_axis_s_last low/high selects left/right, one 24-bit
// sample per beat, left-justified in the word's low 24 bits).
//
// axis_interconnect (the natural IP for the TDEST demux half of this job)
// is flagged unsupported for block-design insertion on this part/Vivado
// version, and the KR260 MCDMA tutorial this project is based on reports
// axis_switch's TDEST handling didn't work for its use case either -- so
// this is hand-written RTL instead, kept deliberately simple: a
// combinational TDEST route plus a 2-state (left/right) unpack sequencer
// per channel.
module axis_mcdma_channel_split (
  input  wire        aclk,
  input  wire        aresetn,

  // MCDMA's combined MM2S stream.
  input  wire [31:0] s_axis_tdata,
  input  wire        s_axis_tvalid,
  output wire        s_axis_tready,
  input  wire        s_axis_tlast,
  input  wire [3:0]  s_axis_tdest,

  // Channel 0 -> i2s2_axis_engine tx_axis_s_*.
  output wire [31:0] m0_axis_tdata,
  output wire        m0_axis_tvalid,
  input  wire        m0_axis_tready,
  output wire        m0_axis_tlast,

  // Channel 1 -> i2s2_axis_engine tx_axis_s_*.
  output wire [31:0] m1_axis_tdata,
  output wire        m1_axis_tvalid,
  input  wire        m1_axis_tready,
  output wire        m1_axis_tlast
);
  wire ch0_sel = (s_axis_tdest == 4'd0);
  wire ch1_sel = (s_axis_tdest == 4'd1);

  wire ch0_in_valid = s_axis_tvalid && ch0_sel;
  wire ch1_in_valid = s_axis_tvalid && ch1_sel;
  wire ch0_in_ready, ch1_in_ready;
  assign s_axis_tready = ch0_sel ? ch0_in_ready : (ch1_sel ? ch1_in_ready : 1'b1);

  axis_stereo_unpack #(.IN_SAMPLE_WIDTH(16)) unpack0 (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(ch0_in_valid), .s_axis_tready(ch0_in_ready),
    .m_axis_tdata(m0_axis_tdata), .m_axis_tvalid(m0_axis_tvalid), .m_axis_tready(m0_axis_tready),
    .m_axis_tlast(m0_axis_tlast)
  );
  axis_stereo_unpack #(.IN_SAMPLE_WIDTH(16)) unpack1 (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(ch1_in_valid), .s_axis_tready(ch1_in_ready),
    .m_axis_tdata(m1_axis_tdata), .m_axis_tvalid(m1_axis_tvalid), .m_axis_tready(m1_axis_tready),
    .m_axis_tlast(m1_axis_tlast)
  );
endmodule

// One incoming 32-bit beat ({right16, left16}, standard interleaved PCM)
// becomes two outgoing beats: left (tlast=0) then right (tlast=1), each
// left-justified into the low 24 bits of a 32-bit word (i2s2_axis_engine
// only reads tx_axis_s_data[23:0]) -- {sample16, 8'b0} shifts a 16-bit
// two's-complement sample into the top of that 24-bit field, matching
// standard 16->24-bit audio left-justification.
module axis_stereo_unpack #(
  parameter int IN_SAMPLE_WIDTH = 16
) (
  input  wire        aclk,
  input  wire        aresetn,
  input  wire [31:0] s_axis_tdata,
  input  wire        s_axis_tvalid,
  output wire        s_axis_tready,
  output reg  [31:0] m_axis_tdata,
  output reg         m_axis_tvalid,
  input  wire        m_axis_tready,
  output reg         m_axis_tlast
);
  reg [IN_SAMPLE_WIDTH-1:0] right_held;
  reg right_pending;

  assign s_axis_tready = !right_pending && (!m_axis_tvalid || m_axis_tready);

  always @(posedge aclk) begin
    if (!aresetn) begin
      m_axis_tvalid <= 1'b0;
      m_axis_tlast  <= 1'b0;
      right_pending <= 1'b0;
      m_axis_tdata  <= 32'b0;
      right_held    <= '0;
    end else begin
      if (m_axis_tvalid && m_axis_tready) m_axis_tvalid <= 1'b0;

      if (right_pending && (!m_axis_tvalid || m_axis_tready)) begin
        m_axis_tdata  <= {8'b0, right_held, 8'b0};
        m_axis_tlast  <= 1'b1;
        m_axis_tvalid <= 1'b1;
        right_pending <= 1'b0;
      end else if (s_axis_tvalid && s_axis_tready) begin
        m_axis_tdata  <= {8'b0, s_axis_tdata[IN_SAMPLE_WIDTH-1:0], 8'b0};
        m_axis_tlast  <= 1'b0;
        m_axis_tvalid <= 1'b1;
        right_held    <= s_axis_tdata[2*IN_SAMPLE_WIDTH-1:IN_SAMPLE_WIDTH];
        right_pending <= 1'b1;
      end
    end
  end
endmodule
