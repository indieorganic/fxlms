`timescale 1ns/1ps
module tb_three_signal_capture;
bit clk=0,aclk=0;always #5 clk=~clk;always #17 aclk=~aclk;
logic rst=0,enable=0,valid=0,ready=0;logic[31:0] limit=513;
logic[255:0] data;wire[63:0] out;wire ov,last,ovtele,tvalid;
integer received=0,packets=0;bit check_data=1,stall=0;logic[63:0] held;bit heldlast,wasstalled=0;bit sawov=0;
anc_trace_record_stream #(.FIFO_DEPTH_LOG2(4)) dut(.audio_clk(aclk),.audio_rst_n(rst),.sample_data(data),.sample_valid(valid),.clk(clk),.rst_n(rst),.enable(enable),.frame_limit(limit),.m_tdata(out),.m_tvalid(tvalid),.m_tlast(last),.m_tready(ready),.fifo_overflow(ov));
logic tick=0,result=0;logic signed[23:0] x=0,e=0,y=0;wire[127:0] latest;
anc_replay_telemetry tele(.clk(clk),.rst_n(rst),.audio_clk(aclk),.audio_rst_n(rst),.sample_tick(tick),.result_valid(result),.x(x),.e(e),.y(y),.latest(latest),.overflow_audio(ovtele));
function automatic [255:0] pattern(input integer f);
 for(int w=0;w<8;w++) pattern[w*32+:32]=32'(f*8+w);
endfunction
always @(posedge aclk) if(ov) sawov=1;
always @(negedge clk) ready=rst&&!stall&&($urandom_range(0,3)!=0);
always @(posedge clk) if(rst) begin
 if(wasstalled && (!tvalid || out!==held || last!==heldlast)) $fatal(1,"AXIS changed under backpressure");
 wasstalled=tvalid&&!ready;held=out;heldlast=last;
 if(tvalid&&ready&&check_data) begin
   if(out!==64'((64'(received/4*8+(received%4)*2+1)<<32)|32'(received/4*8+(received%4)*2))) $fatal(1,"payload order %d",received);
   if(last!==((received==1023)||(received==2047)||(received==2051))) $fatal(1,"TLAST %d",received);
   if(last) packets++;
   received++;
 end
end else wasstalled=0;
initial begin
 repeat(5) @(negedge clk);rst=1;enable=1;repeat(5) @(negedge aclk);
 for(int n=0;n<520;n++) begin data=pattern(n);valid=1;@(negedge aclk);valid=0;repeat(12) @(negedge aclk);end
 repeat(300) @(negedge clk);
 if(received!=513*4||packets!=3||sawov) $fatal(1,"capture count/overflow %d %d",received,packets);
 // Atomic coherent crossing and transaction identity, independent of mic frame rate.
 for(int n=1;n<=20;n++) begin
  @(negedge clk);tick=1;x=n;e=-n;@(negedge clk);tick=0;
  repeat(10) @(negedge clk);y=3*n;result=1;@(negedge clk);result=0;
  repeat(15) @(negedge aclk);
  if(latest[127:96]!=n || $signed(latest[23:0])!=n || $signed(latest[55:32])!=-n || $signed(latest[87:64])!=3*n || latest[31:24]!=1 || ovtele) $fatal(1,"replay crossing %d",n);
 end
 // Reset, deliberate overflow, and finite acquisition despite dropped frames.
 check_data=0;rst=0;enable=0;repeat(5) @(negedge clk);rst=1;limit=100;enable=1;stall=1;repeat(5) @(negedge aclk);
 for(int n=0;n<110;n++) begin data=pattern(n);valid=1;@(negedge aclk);end
 valid=0;repeat(5) @(negedge aclk);
 if(!sawov || dut.seen!=100) $fatal(1,"overflow must not extend physical capture");
 $display("THREE_SIGNAL_CAPTURE_PASS: 513 frames, randomized backpressure, final partial packet, finite overflow, coherent replay CDC");$finish;
end
initial begin #5000000;$fatal(1,"timeout");end
endmodule
