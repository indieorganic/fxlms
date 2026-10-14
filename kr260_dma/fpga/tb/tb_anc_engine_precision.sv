`timescale 1ns/1ps
module tb_anc_engine_precision;
  wire [23:0] path_read_data;
  logic clk=0;always #5 clk=~clk;
  logic rst_n=0,start_anc=0,sample_tick=0,load_shat=0;
  logic [9:0] shat_addr=0,debug_addr=0;
  logic signed [23:0] shat_data=0,x_in=0,err_in=0,y_out;
  wire [23:0] debug_data;wire idle,y_valid;
  anc_engine_core #(.TAPS(16),.SHAT_TAPS(8)) dut(.*);
  task upload(input integer addr,value);
    @(negedge clk);load_shat=1;shat_addr=10'(addr);shat_data=24'(value);
    @(negedge clk);load_shat=0;
  endtask
  task sample(input integer x,e);
    @(negedge clk);x_in=24'(x*256);err_in=24'(e*256);sample_tick=1;
    @(negedge clk);sample_tick=0;wait(y_valid);@(negedge clk);
  endtask
  initial begin
    repeat(3) @(negedge clk);rst_n=1;wait(idle);
    upload(0,8388352);upload(1000,0);
    repeat(10) sample(10000,-10000);
    if(dut.nonzero_updates || dut.weights[0]) $fatal(1,"mu=0 did not freeze");
    upload(1000,24576);
    for(integer k=0;k<16;k++) dut.weights[k]=4<<24;
    sample(0,0);sample(20000,-20000);
    if(!dut.w_clamps) $fatal(1,"clamp not exercised");
    if(dut.weight_peak>(4<<24)) $fatal(1,"weight bound failed");
    @(negedge clk);start_anc=1;@(negedge clk);start_anc=0;wait(idle);@(negedge clk);
    if(dut.nonzero_updates || dut.max_update || dut.weight_peak) $fatal(1,"diagnostics not reset");
    if(dut.mu_q15!=24576 || dut.shat[0]!=32767) $fatal(1,"configuration lost on start");
    for(integer k=0;k<16;k++) if(dut.weights[k]) $fatal(1,"weights not cleared");
    $display("ANC_ENGINE_PRECISION_PASS");$finish;
  end
endmodule
