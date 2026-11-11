`timescale 1ns/1ps
// Diagnostic-only atomic 256-bit frames, serialized as four little-endian
// 64-bit AXIS beats. TLAST is asserted only on the last beat of each packet.
// Limit counts source frames including drops; overflow must invalidate capture.
module anc_trace_record_stream #(
  parameter int PACKET_FRAMES=256, FIFO_DEPTH_LOG2=12
)(
  input logic audio_clk,audio_rst_n,
  input logic [255:0] sample_data,
  input logic sample_valid,
  input logic clk,rst_n,enable,
  input logic [31:0] frame_limit,
  output logic [63:0] m_tdata,
  output logic m_tvalid,m_tlast,
  input logic m_tready,
  output logic fifo_overflow
);
  logic en1,en2;
  logic [31:0] lim1,lim2,seen;
  localparam int PW=PACKET_FRAMES>1?$clog2(PACKET_FRAMES):1;
  logic [PW-1:0] packet_index;
  wire capture_open=en2 && seen<lim2;
  wire last_frame=(packet_index==PACKET_FRAMES-1)||(seen==lim2-1);
  always_ff @(posedge audio_clk or negedge audio_rst_n) begin
    if(!audio_rst_n) begin en1<=0;en2<=0;lim1<=0;lim2<=0;seen<=0;packet_index<=0;end
    else begin
      en1<=enable;en2<=en1;lim1<=frame_limit;lim2<=lim1;
      if(!en2) begin seen<=0;packet_index<=0;end
      else if(sample_valid&&capture_open) begin
        seen<=seen+1;
        if(last_frame) packet_index<=0;else packet_index<=packet_index+1'b1;
      end
    end
  end
  wire empty,rdvalid;wire [256:0] rddata;
  logic pending,holding;logic [256:0] held;logic [1:0] beat;
  wire fetch=enable&&!empty&&!pending&&!holding;
  audio_cdc_fifo #(.WIDTH(257),.DEPTH_LOG2(FIFO_DEPTH_LOG2),.RESET_READ_DATA(0)) fifo_i(
    .wr_clk(audio_clk),.wr_rst_n(audio_rst_n),.wr_data({last_frame,sample_data}),
    .wr_en(sample_valid&&capture_open),.wr_full(),.wr_overflow(fifo_overflow),
    .rd_clk(clk),.rd_rst_n(rst_n),.rd_data(rddata),.rd_valid(rdvalid),
    .rd_en(fetch),.rd_empty(empty),.rd_underflow());
  assign m_tvalid=holding;
  assign m_tdata=held[beat*64+:64];
  assign m_tlast=holding&&held[256]&&beat==3;
  always_ff @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin pending<=0;holding<=0;held<=0;beat<=0;end
    else begin
      if(fetch) pending<=1;
      if(rdvalid) begin held<=rddata;holding<=1;pending<=0;beat<=0;end
      if(holding&&m_tready) begin
        if(beat==3) begin holding<=0;beat<=0;end
        else beat<=beat+1'b1;
      end
    end
  end
endmodule
