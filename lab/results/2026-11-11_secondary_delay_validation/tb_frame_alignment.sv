`timescale 1ns/1ps
module tb_frame_alignment;
reg clk=0,rst=0; always #5 clk=~clk;
wire lr,rise,fall;wire[4:0] pos;wire valid;wire signed[23:0] l,r;
audio_clk_gen cg(.audio_clk(clk),.audio_rst_n(rst),.lrclk(lr),.bclk_rise_en(rise),.bclk_fall_en(fall),.bit_pos(pos),.mclk(),.bclk());
i2s_rx rx(.audio_clk(clk),.audio_rst_n(rst),.lrclk(lr),.bclk_rise_en(rise),.bit_pos(pos),.sdata(1'b0),.adc_left_q23(l),.adc_right_q23(r),.frame_valid(valid));
integer cycle=0,boundary=-1,frames=0;reg signed[23:0] command=0,snapshot=0;
always @(posedge clk) if(rst) begin
 cycle=cycle+1;
 if(fall&&!lr&&pos==0) begin boundary=cycle; snapshot<=command;end
 if(valid) begin
  if(cycle-boundary!=1) $fatal(1,"ADC record not one audio clock after DAC acceptance");
  if(snapshot!==command) $fatal(1,"snapshot mismatch");
  frames=frames+1;
 end
end
always @(negedge clk) if(rst&&cg.ctr==1023) command=command+1;
initial begin repeat(3) @(negedge clk);rst=1;repeat(8195) @(negedge clk);
 if(frames!=8) $fatal(1,"wrong count %d",frames);
 $display("FRAME_ALIGNMENT_PASS frames=%0d: command accepted at boundary; completed ADC frame recorded one audio clock later",frames);$finish;end
endmodule
