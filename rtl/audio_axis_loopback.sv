`timescale 1ns/1ps

// Phase-II bit-exact audio-frame loopback.
//
// One 64-bit frame contains two signed Q1.23 samples:
//   [23:0]  channel 0 sample, [31:24] channel 0 flags
//   [55:32] channel 1 sample, [63:56] channel 1 flags
//
// The one-entry elastic buffer breaks the combinational ready path while
// preserving every AXI4-Stream byte-enable and packet boundary.  This module
// intentionally has no Xilinx primitives and is suitable for standalone RTL
// simulation as well as synthesis above the Vivado block design.
module audio_axis_loopback (
  input  logic        aclk,
  input  logic        aresetn,

  input  logic [63:0] s_axis_tdata,
  input  logic [7:0]  s_axis_tkeep,
  input  logic        s_axis_tlast,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,

  output logic [63:0] m_axis_tdata,
  output logic [7:0]  m_axis_tkeep,
  output logic        m_axis_tlast,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready
);

  logic [63:0] data_q;
  logic [7:0]  keep_q;
  logic        last_q;
  logic        valid_q;

  assign s_axis_tready = !valid_q || m_axis_tready;
  assign m_axis_tdata  = data_q;
  assign m_axis_tkeep  = keep_q;
  assign m_axis_tlast  = last_q;
  assign m_axis_tvalid = valid_q;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      data_q  <= '0;
      keep_q  <= '0;
      last_q  <= 1'b0;
      valid_q <= 1'b0;
    end else if (s_axis_tready) begin
      valid_q <= s_axis_tvalid;
      if (s_axis_tvalid) begin
        data_q <= s_axis_tdata;
        keep_q <= s_axis_tkeep;
        last_q <= s_axis_tlast;
      end
    end
  end

endmodule
