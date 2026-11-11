`timescale 1ns/1ps
// Passive observer: exact accepted FxLMS x/e and y with sequence/latency.
// A complete transaction crosses clock domains atomically through a FIFO.
// Overflow is sticky and must invalidate the containing diagnostic capture.
module anc_replay_telemetry(
 input logic clk,rst_n,audio_clk,audio_rst_n,
 input logic sample_tick,result_valid,
 input logic signed [23:0] x,e,y,
 output logic [127:0] latest,
 output logic overflow_audio
);
 logic signed [23:0] x_hold,e_hold;
 logic [31:0] seq;
 logic [15:0] age;
 logic active,overflow_pl;
 wire full,overflow_now,empty,rdvalid;
 wire [127:0] rddata;
 logic rd_pending;
 wire take_result=result_valid&&active;
 // words: x+flags, e+latency low byte, y+latency high byte, sequence.
 wire [127:0] packet={seq+32'd1,age[15:8],y,age[7:0],e_hold,8'h01,x_hold};
 always_ff @(posedge clk or negedge rst_n) begin
   if(!rst_n) begin x_hold<=0;e_hold<=0;seq<=0;age<=0;active<=0;overflow_pl<=0;end
   else begin
     if(sample_tick) begin x_hold<=x;e_hold<=e;age<=0;active<=1;
       if(active) overflow_pl<=1;
     end
     else if(active&&age!=16'hffff) age<=age+1'b1;
     if(take_result) begin seq<=seq+1;active<=0;end
     if(overflow_now || (active&&age==16'hffff)) overflow_pl<=1;
   end
 end
 audio_cdc_fifo #(.WIDTH(128),.DEPTH_LOG2(4)) fifo_i(
   .wr_clk(clk),.wr_rst_n(rst_n),.wr_data(packet),.wr_en(take_result),
   .wr_full(full),.wr_overflow(overflow_now),
   .rd_clk(audio_clk),.rd_rst_n(audio_rst_n),.rd_data(rddata),.rd_valid(rdvalid),
   .rd_en(!empty&&!rd_pending),.rd_empty(empty),.rd_underflow());
 logic ov1;
 always_ff @(posedge audio_clk or negedge audio_rst_n) begin
   if(!audio_rst_n) begin latest<=0;rd_pending<=0;ov1<=0;overflow_audio<=0;end
   else begin
     ov1<=overflow_pl;overflow_audio<=ov1;
     if(!empty&&!rd_pending) rd_pending<=1;
     if(rdvalid) begin latest<=rddata;rd_pending<=0;end
   end
 end
endmodule
