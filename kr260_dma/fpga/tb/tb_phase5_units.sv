`timescale 1ns/1ps
module tb_phase5_units;
  bit clk=0,aclk=0; always #6.25 clk=~clk; always #20.345 aclk=~aclk;
  logic rst=0,wr=0,rd=0;
  logic [47:0] din=0;
  wire [47:0] dout;
  wire full,empty,valid,overflow,underflow;
  audio_cdc_fifo fifo(aclk,rst,din,wr,full,overflow,clk,rst,dout,valid,rd,empty,underflow);
  logic en=0,locked=1,frame=0,tick=0,idle=1,ff=0,hb=0;
  logic [31:0] wd=0;
  wire [3:0] faults;
  audio_fault_monitor #(.FRAME_TIMEOUT_CYCLES(20),.PROCESS_TIMEOUT_CYCLES(8)) monitor(
    clk,rst,en,locked,frame,tick,idle,ff,wd,hb,faults);
  logic signed [23:0] yi=0,gain=8388607;
  logic yv=0,mute=1,force_mute=0;
  logic [23:0] threshold=1048576;
  logic [7:0] ramp=0;
  wire signed [23:0] dl,dr;
  wire clipped;
  audio_output_stage stage(aclk,rst,yi,yv,gain,threshold,mute,force_mute,ramp,dl,dr,clipped);
  task automatic push(input [47:0] value);
    @(negedge aclk);din=value;wr=1;
    @(negedge aclk);wr=0;
  endtask
  task automatic pop(input [47:0] value);
    wait(!empty);@(negedge clk);rd=1;
    @(negedge clk);rd=0;
    if(!valid || dout!==value) $fatal(1,"FIFO atomic/order failure");
  endtask
  task automatic sample(input logic signed [23:0] value);
    @(negedge aclk);yi=value;yv=1;
    @(negedge aclk);yv=0;
  endtask
  task automatic restart;
    @(negedge clk);en=0;repeat(2) @(negedge clk);en=1;
  endtask
  initial begin
    repeat(4) @(negedge clk);rst=1;
    // Exactly four entries, including pointer wrap and nonidentical channels.
    repeat(3) begin
      for(int k=0;k<4;k++) push({24'(k+1),24'(-k-1)});
      if(!full) $fatal(1,"FIFO capacity");
      @(negedge aclk);wr=1;din='1;#1;if(!overflow) $fatal(1,"overflow missing");
      @(negedge aclk);wr=0;
      for(int k=0;k<4;k++) pop({24'(k+1),24'(-k-1)});
      repeat(4) @(negedge aclk);
      if(!empty) $fatal(1,"FIFO not empty");
    end
    @(negedge clk);rd=1;#1;if(!underflow) $fatal(1,"underflow missing");
    @(negedge clk);rd=0;
    sample(0);mute=0;sample(8388607);
    if(dl!==1048576 || dr!==dl || !clipped) $fatal(1,"positive limiter");
    sample(-8388608);
    if(dl!==-1048576 || !clipped) $fatal(1,"negative limiter");
    force_mute=1;#1;if(dl!==0) $fatal(1,"fault mute");force_mute=0;
    mute=1;#1;if(dl!==0) $fatal(1,"mute");
    restart();locked=0;repeat(2) @(negedge clk);if(!faults[0]) $fatal(1,"clock fault");
    locked=1;restart();ff=1;repeat(2) @(negedge clk);ff=0;if(!faults[1]) $fatal(1,"FIFO fault latch");
    restart();repeat(22) @(negedge clk);if(!faults[2]) $fatal(1,"missing frame timeout");
    restart();tick=1;idle=0;@(negedge clk);tick=0;
    repeat(10) @(negedge clk);if(!faults[2]) $fatal(1,"processing timeout");idle=1;
    restart();wd=4;repeat(6) @(negedge clk);if(!faults[3]) $fatal(1,"watchdog");
    restart();hb=1;repeat(10) @(negedge clk);if(faults) $fatal(1,"heartbeat false fault");
    en=0;@(negedge clk);if(faults) $fatal(1,"fault recovery");
    $display("PHASE5_UNITS_PASS");$finish;
  end
  initial begin #1ms;$fatal(1,"unit timeout");end
endmodule
