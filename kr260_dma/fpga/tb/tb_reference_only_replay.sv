`timescale 1ns/1ps
`ifndef REFERENCE_TAPS
`define REFERENCE_TAPS 256
`endif
module tb_reference_only_replay;
  localparam int TAPS=`REFERENCE_TAPS,AW=(TAPS<2)?1:$clog2(TAPS);
  logic clk=0;always #5 clk=~clk;
  logic rst_n=0,load_begin=0,coef_we=0,sample_valid=0,transport_fault=0,stop=0;
  logic [AW-1:0] coef_addr=0;logic signed [23:0] coef_data=0,reference_in=0;
  logic [5:0] cfg_fraction=0;logic [16:0] cfg_ramp_step=64;
  logic [23:0] cfg_limit=65536,cfg_guard=58982;
  wire [2:0] ready,valid,limited,loaded,busy,av;
  wire signed [23:0] command[3],ar[3],ae[3];wire [4:0] faults[3];
  logic signed [23:0] error_input[3];
  for(genvar k=0;k<3;k++)begin:copies
    reference_only_anc_stream #(.TAPS(TAPS)) dut(
      .clk,.rst_n,.load_begin,.coef_we,.coef_addr,.coef_data,.cfg_fraction,.cfg_ramp_step,.cfg_limit,.cfg_guard,
      .sample_valid,.sample_ready(ready[k]),.reference_in,.error_analysis_in(error_input[k]),.transport_fault,.stop,
      .command_out(command[k]),.command_valid(valid[k]),.limited(limited[k]),.loaded(loaded[k]),.busy(busy[k]),.faults(faults[k]),
      .analysis_reference(ar[k]),.analysis_error(ae[k]),.analysis_valid(av[k])
    );
  end
  string coefs,replay,errpath;int cf,rf,ef,rc,value,x,y,err,frac,cycles,n=0,max_samples=0;logic [31:0] noise=32'h98765432;
  initial begin
    if(!$value$plusargs("coefs=%s",coefs) || !$value$plusargs("replay=%s",replay) || !$value$plusargs("errors=%s",errpath) || !$value$plusargs("fraction=%d",frac))$fatal(1,"missing arguments");
    rc=$value$plusargs("max_samples=%d",max_samples);
    cf=$fopen(coefs,"r");rf=$fopen(replay,"r");ef=$fopen(errpath,"r");if(!cf||!rf||!ef)$fatal(1,"cannot open replay inputs");
    error_input[0]=0;error_input[1]=0;error_input[2]=0;
    repeat(3)@(negedge clk);rst_n=1;cfg_fraction=6'(frac);
    @(negedge clk);load_begin=1;@(negedge clk);load_begin=0;
    for(int j=0;j<TAPS;j++)begin
      rc=$fscanf(cf,"%h\n",value);if(rc!=1)$fatal(1,"coefficient file length");
      @(negedge clk);coef_we=1;coef_addr=AW'(j);coef_data=24'(value);
      @(negedge clk);coef_we=0;#1;
    end
    if(loaded!=3'b111 || ready!=3'b111)$fatal(1,"not loaded");
    while(!$feof(rf) && (max_samples==0 || n<max_samples))begin
      rc=$fscanf(rf,"%d %d\n",x,y);if(rc!=2)$fatal(1,"bad replay line");
      rc=$fscanf(ef,"%d\n",err);if(rc!=1)$fatal(1,"missing error sample");
      noise={noise[30:0],noise[31]^noise[21]^noise[1]^noise[0]};
      @(negedge clk);sample_valid=1;reference_in=24'(x);error_input[1]=24'(err);
      error_input[2]=(n%127==0)?24'sh7fffff:(n%127==1)?24'sh800000:noise[23:0];
      @(negedge clk);sample_valid=0;cycles=0;
      for(int j=0;j<3;j++)if(!av[j] || ar[j]!==24'(x) || ae[j]!==error_input[j])$fatal(1,"analysis capture mismatch");
      while(valid==0 && cycles<2*TAPS+25)begin @(negedge clk);cycles++;end
      if(valid!=3'b111 || ready!=3'b111 || limited!=0 || cycles!=2*TAPS+20)$fatal(1,"handshake or latency sample%d cycles%d",n,cycles);
      for(int j=0;j<3;j++)if(command[j]!==24'(y) || faults[j])$fatal(1,"replay mismatch sample%d instance%d got%d expected%d faults%h",n,j,command[j],y,faults[j]);
      if(cycles>=4166)$fatal(1,"missed 24kHz deadline at100MHz");
      n++;
    end
    $fclose(cf);$fclose(rf);$fclose(ef);
    $display("REFERENCE_ONLY_REPLAY_PASS taps=%0d samples=%0d cycles=%0d error_streams=zero,recorded,noise_and_rails",TAPS,n,2*TAPS+20);$finish;
  end
  initial begin #(64'd15000000000); $fatal(1,"replay timeout");end
endmodule
