`timescale 1ns/1ps
module tb_anc_engine_guard;
  logic clk=0;always #5 clk=~clk;
  logic rst_n=0,enabled=1,active=0,frame=0;
  logic signed [23:0] ref_raw=0,err_raw=0,dac=0;
  logic limiter_active=0;
  wire tripped;wire [319:0] telemetry;
  anc_engine_guard #(.FS_HZ(1000)) dut(.*);
  wire signed [23:0] guarded_left, guarded_right;
  audio_output_stage output_i(.audio_clk(clk),.audio_rst_n(rst_n),
    .y_in(24'sd100000),.y_in_valid(frame),.gain_q23(24'sd4194304),
    .limiter_threshold_q23(24'd65536),.mute(1'b0),.force_mute(tripped),
    .gain_ramp_step(8'd0),.dac_left_q23(guarded_left),.dac_right_q23(guarded_right),.saturated());
  task tick(input integer x,e,y);
    @(negedge clk);ref_raw=24'(x*256);err_raw=24'(e*256);dac=24'(y*256);frame=1;
    @(negedge clk);frame=0;
  endtask
  task reset_baseline;
    rst_n=0;active=0;repeat(3) @(negedge clk);rst_n=1;
    // Error ten times reference must not cause a convergence reset.
    repeat(1200) tick(100,1000,0);
    active=1;
  endtask
  initial begin
    reset_baseline();
    repeat(1500) tick(100,1000,1);
    if(tripped) $fatal(1,"unequal mic levels tripped");
    if(guarded_left==0) $fatal(1,"output did not start");
    repeat(500) tick(400,4000,1);
    if(tripped) $fatal(1,"common external burst tripped");
    repeat(500) tick(100,8000,1);
    if(!telemetry[1]) $fatal(1,"wrong path growth did not trip");
    if(guarded_left || guarded_right) $fatal(1,"guard failed to mute DAC stage");
    active=0;enabled=0;repeat(10) @(negedge clk);
    if(!tripped) $fatal(1,"trip lost after stopping");
    enabled=1;reset_baseline();repeat(200) tick(100,1000,1);
    for(integer k=0;k<100;k++) tick(100,(k&1)?-8000:8000,1);
    if(!telemetry[2]) $fatal(1,"high frequency growth did not trip");
    reset_baseline();tick(100,30000,0);
    if(!telemetry[0]) $fatal(1,"raw peak not independently protected");
    rst_n=0;repeat(3) @(negedge clk);rst_n=1;active=1;tick(0,0,0);
    if(!telemetry[3]) $fatal(1,"missing baseline accepted");
    // Simultaneous peak and missing-baseline reasons must both survive.
    rst_n=0;repeat(3) @(negedge clk);rst_n=1;active=1;tick(0,30000,0);
    if((telemetry[3:0]&9)!=9) $fatal(1,"simultaneous reasons lost");
    active=0;repeat(10) tick(0,0,0);active=1;tick(0,0,0);
    if((telemetry[3:0]&9)!=9) $fatal(1,"trip lost across mode session");
    // Oscillatory baseline: high-frequency power already present must not
    // be mistaken for new controller-generated high-frequency growth.
    rst_n=0;active=0;repeat(3) @(negedge clk);rst_n=1;
    for(integer k=0;k<1200;k++) tick((k&1)?-1000:1000,(k&1)?-2000:2000,0);
    active=1;
    for(integer k=0;k<1000;k++) tick((k&1)?-1000:1000,(k&1)?-2000:2000,1);
    if(tripped) $fatal(1,"unchanged oscillatory baseline tripped");
    // A single limiter pulse is counted once, independently of ADC frame.
    @(negedge clk);limiter_active=1;
    @(negedge clk);limiter_active=0;
    if(telemetry[319:288]!=1) $fatal(1,"limiter event count");
    rst_n=0;active=0;repeat(3) @(negedge clk);rst_n=1;
    repeat(1200) tick(0,0,0);active=1;repeat(500) tick(0,0,0);
    if(tripped) $fatal(1,"silent baseline tripped without output");
    tick(0,30000,0);
    if(!telemetry[0] || telemetry[287:256]!=500) $fatal(1,"trip frame or raw peak detection latency");
    $display("ANC_ENGINE_GUARD_PASS");$finish;
  end
endmodule
