`timescale 1ns/1ps
module tb_reference_board_top;
 logic pl=0,au=0;always #5 pl=~pl;always #17 au=~au;
 logic resetn=0,enable=0,load=0,tick=0,yvalid=0,mute=1;
 logic [2:0] mode=3;logic [9:0] addr=0,read_addr=0;
 logic signed [23:0] data=0,x=0,e=0,y=0,gain=8388607;
 logic [31:0] transport=0;
 kr260_axil_dma_top dut(.clk_25m(pl),.i2s_adc_sdata(1'b0));
 task put(input integer a,v);
  @(negedge pl);addr=10'(a);data=24'(v);load=1;
  @(negedge pl);load=0;repeat(4)@(negedge pl);
 endtask
 task frame(input integer value,expected);
  int wait_cycles;
  @(negedge pl);x=24'(value);tick=1;@(negedge pl);tick=0;wait_cycles=0;
  while(!dut.core_y_valid && wait_cycles<600)begin @(negedge pl);wait_cycles++;end
  if(!dut.core_y_valid || dut.core_y_out!==24'(expected) || wait_cycles!=532)$fatal(1,"core route/latency");
  @(negedge au);y=dut.core_y_out;yvalid=1;@(negedge au);yvalid=0;
  repeat(5)@(negedge au);
 endtask
 initial begin
  force dut.pl_clk=pl;force dut.audio_clk=au;force dut.audio_clk_tx=pl;
  force dut.pl_resetn=resetn;force dut.dma_sw_reset=0;force dut.audio_enable=enable;
  force dut.audio_mmcm_locked=1;force dut.wav_fabric_reset=0;
  force dut.mode=mode;force dut.load_shat=load;force dut.shat_load_addr=addr;force dut.shat_load_data=data;
  force dut.shat_read_addr=read_addr;force dut.core_sample_tick=tick;force dut.core_start_anc=0;
  force dut.core_x_in=x;force dut.core_err_in=e;force dut.id_enable=0;
  force dut.output_gain_q23=gain;force dut.output_gain_ramp_step=0;
  force dut.output_mute=mute;force dut.limiter_threshold_q23=65536;
  force dut.loopback_enable=0;force dut.wav_record_enable=0;force dut.wav_replay_enable=0;
  force dut.adc_frame_valid=0;force dut.adc_err_raw=e;force dut.adc_ref_raw=x;
  force dut.fault_a2=0;force dut.live_faults=transport;
  force dut.y_out_audio=y;force dut.y_out_audio_valid=yvalid;
  repeat(10)@(negedge pl);resetn=1;repeat(1200)@(negedge pl);
  // Exact identity, no extra sign inversion or Q23 output gain loss.
  put(1003,(65536<<6)|20);
  for(int j=0;j<256;j++)put(j,j==0?1048576:0);
  put(1001,3);read_addr=0;repeat(5)@(negedge pl);
  if(dut.shat_read_data!==1048576)$fatal(1,"actual bank3 readback");
  read_addr=841;repeat(5)@(negedge pl);if(!(dut.shat_read_data&1))$fatal(1,"not loaded");
  enable=1;mode=7;mute=0;repeat(15)@(negedge au);
  e=8388607;frame(1000,1000);if(dut.dac_left_q23!==1000)$fatal(1,"positive direct DAC mapping");
  e=-8388608;force dut.engine_trip=1;frame(-1000,-1000);
  if(dut.dac_left_q23!==-1000 || dut.reference_faults)$fatal(1,"error/legacy guard affected reference output");
  release dut.engine_trip;
  gain=0;repeat(5)@(negedge au);if(dut.dac_left_q23)$fatal(1,"silent baseline failed");
  gain=8388607;repeat(5)@(negedge au);if(dut.dac_left_q23)$fatal(1,"stale command resurrected");
  frame(1000,1000);mute=1;repeat(5)@(negedge au);if(dut.dac_left_q23)$fatal(1,"manual mute failed");
  mute=0;repeat(5)@(negedge au);if(dut.dac_left_q23)$fatal(1,"mute resurrection");
  frame(60000,0);read_addr=840;repeat(8)@(negedge au);
  if(!(dut.shat_read_data&2) || dut.dac_left_q23)$fatal(1,"reference guard/mute failed");
  mode=3;repeat(5)@(negedge au);if(!(dut.reference_faults&2))$fatal(1,"lost diagnostic fault on idle");
  $display("REFERENCE_BOARD_TOP_PASS");$finish;
 end
 initial begin #1000000;$fatal(1,"timeout");end
endmodule
