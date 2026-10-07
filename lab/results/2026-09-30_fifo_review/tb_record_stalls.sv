`timescale 1ns/1ps
module tb_record_stalls;
 bit ac=0,pc=0;always #20.345052083 ac=~ac;always #5 pc=~pc;
 logic ar=0,pr=0,en=0,ready=0,valid=0;
 logic signed [23:0] l=0,r=0; wire [63:0] data;wire tv,tl,ov,uf;
 int produced=0,received=0,dropped=0,gaps=0,last_value=0,ticks=0;
 real first_drop=0,stall_start=0;
 i2s_record_stream dut(.audio_clk(ac),.audio_rst_n(ar),.sample_left(l),.sample_right(r),.sample_valid(valid),.anc_active(1'b0),.clk(pc),.rst_n(pr),.enable(en),.m_tdata(data),.m_tvalid(tv),.m_tready(ready),.m_tlast(tl),.fifo_overflow(ov),.fifo_underflow(uf));
 always @(negedge ac) begin
  if (!ar || !en) begin valid=0;ticks=0;end
  else begin
   valid=0;ticks++;
   if(ticks==1024)begin ticks=0;produced++;l=produced;r=-produced;valid=1;end
  end
 end
 always @(posedge ac) if(ar && ov)begin dropped++;if(dropped==1)first_drop=$realtime;end
 always @(posedge pc) if(pr && tv && ready) begin
  if(data[23:0]!=last_value+1)gaps++;
  last_value=data[23:0];received++;
  if(!tl || $signed(data[55:32])!=-$signed(data[23:0]))$fatal(1,"packing");
 end
 task automatic reset_case;
  en=0;ready=0;ar=0;pr=0;#200;
  produced=0;received=0;dropped=0;gaps=0;last_value=0;first_drop=0;
  @(negedge ac);ar=1;@(negedge pc);pr=1;en=1;ready=1;
 endtask
 initial begin
  reset_case();wait(received>=100);@(negedge pc);en=0;#500;
  if(dropped || gaps)$fatal(1,"continuous case dropped data");
  $display("CONTINUOUS_PASS frames=%0d drops=%0d gaps=%0d",received,dropped,gaps);
  reset_case();wait(received>=24);@(negedge pc);ready=0;stall_start=$realtime;
  #2000000;@(negedge pc);ready=1;#2000000;en=0;#10000;
  if(!dropped || !gaps)$fatal(1,"expected mid-capture drops and sequence gaps");
  $display("MID_CAPTURE_REPRO drops=%0d gaps=%0d first_overflow_after_us=%0.3f",dropped,gaps,(first_drop-stall_start)/1000);
  reset_case();wait(received>=100);@(negedge pc);ready=0;stall_start=$realtime;
  #2000000;en=0;#1000;
  if(received!=100 || gaps || !dropped)$fatal(1,"expected complete prefix and trailing overflow");
  $display("POST_CAPTURE_REPRO requested=100 received=%0d captured_gaps=%0d trailing_drops=%0d first_overflow_after_us=%0.3f",received,gaps,dropped,(first_drop-stall_start)/1000);
  $display("RECORD_STALL_REVIEW_PASS");$finish;
 end
 initial begin #30000000;$fatal(1,"timeout");end
endmodule
