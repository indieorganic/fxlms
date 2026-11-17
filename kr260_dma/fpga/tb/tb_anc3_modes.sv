`timescale 1ns/1ps
// Real combined top; only PS/DMA block design and clock wizard are stubbed.
module tb_anc3_modes;
  logic pl=0,au=0;
  always #5 pl=~pl;
  always #17 au=~au;
  logic resetn=0,enable=0,frame=0,load=0;
  logic [2:0] mode=3;
  logic [9:0] addr=0,read_addr=0;
  logic signed [23:0] data=0,err=0;
`ifndef ENGINE_OBJECTIVE
`define ENGINE_OBJECTIVE 0
`endif
  kr260_anc3_top #(.ENGINE_UPDATE_OBJECTIVE(`ENGINE_OBJECTIVE)) dut(.clk_25m(pl),.i2s_adc_sdata(1'b0));
  initial begin
    if (dut.engine_i.UPDATE_OBJECTIVE != `ENGINE_OBJECTIVE)
      $fatal(1,"Engine objective parameter did not reach core");
  end
  task tick;
    @(negedge au);frame=1;@(negedge au);frame=0;
  endtask
  task put(input integer a,v);
    @(negedge pl);addr=10'(a);data=24'(v);load=1;
    @(negedge pl);load=0;repeat(4) @(negedge pl);
  endtask
  initial begin
    force dut.pl_clk=pl;force dut.audio_clk=au;force dut.audio_clk_tx=pl;
    force dut.pl_resetn=resetn;force dut.dma_sw_reset=0;force dut.audio_enable=enable;
    force dut.audio_mmcm_locked=1;force dut.wav_fabric_reset=0;
    force dut.mode=mode;force dut.load_shat=load;force dut.shat_load_addr=addr;force dut.shat_load_data=data;
    force dut.shat_read_addr=read_addr;force dut.core_sample_tick=0;force dut.core_start_anc=0;
    force dut.output_gain_q23=4194304;force dut.output_gain_ramp_step=0;
    force dut.output_mute=0;force dut.limiter_threshold_q23=65536;
    force dut.loopback_enable=0;force dut.wav_record_enable=0;force dut.wav_replay_enable=0;
    force dut.adc_frame_valid=frame;force dut.adc_err_raw=err;force dut.adc_ref_raw=25600;
    force dut.fault_a2=0;force dut.y_in_selected=100000;force dut.y_in_selected_valid=frame;
    repeat(10) @(negedge pl);resetn=1;repeat(1200) @(negedge pl);
    put(0,24'h123456);put(1001,1);read_addr=0;repeat(5) @(negedge pl);
    if(dut.shat_read_data!==24'd0) $fatal(1,"removed bank1 must read zero");
    put(1001,2);repeat(5) @(negedge pl);
    if(dut.shat_read_data!==24'h123400) $fatal(1,"Engine bank readback");
    put(1001,0);
    // Ownership stays with the in-flight core even when software selects another.
    mode=6;force dut.reference_idle=0;force dut.reference_y_valid=0;
    force dut.engine_idle=1;force dut.engine_y_valid=0;
    force dut.fxlms_idle=1;force dut.fxlms_y_valid=0;
    #1;if(dut.core_idle || dut.engine_response || !dut.reference_response) $fatal(1,"reference->engine lost owner");
    force dut.reference_idle=1;force dut.reference_y_valid=1;
    #1;if(!dut.core_y_valid || dut.engine_response) $fatal(1,"draining reference valid lost");
    mode=7;force dut.reference_y_valid=0;force dut.engine_idle=0;
    #1;if(dut.core_idle || !dut.engine_response) $fatal(1,"engine->reference lost owner");
    release dut.reference_idle;release dut.reference_y_valid;release dut.engine_idle;release dut.engine_y_valid;
    release dut.fxlms_idle;release dut.fxlms_y_valid;mode=3;

    // FxLMS ownership survives switching to an alternative core, and vice versa.
    force dut.reference_idle=1;force dut.reference_y_valid=0;
    force dut.engine_idle=1;force dut.engine_y_valid=0;
    force dut.fxlms_idle=0;force dut.fxlms_y_valid=0;
    mode=6;#1;if(dut.core_idle || dut.engine_response) $fatal(1,"FxLMS owner lost on mode6");
    mode=7;#1;if(dut.core_idle || dut.reference_response) $fatal(1,"FxLMS owner lost on mode7");
    force dut.fxlms_y_out=111;force dut.fxlms_y_valid=1;
    #1;if(!dut.core_y_valid || dut.core_y_out!==111) $fatal(1,"FxLMS completion lost");
    force dut.fxlms_idle=1;force dut.fxlms_y_valid=0;mode=2;
    force dut.engine_idle=0;force dut.engine_y_valid=1;force dut.engine_y_out=222;
    #1;if(!dut.core_y_valid || dut.core_y_out!==222) $fatal(1,"engine completion lost on mode2");
    force dut.engine_idle=1;force dut.engine_y_valid=0;
    force dut.reference_idle=0;force dut.reference_y_valid=1;force dut.reference_y_out=333;
    #1;if(!dut.core_y_valid || dut.core_y_out!==333) $fatal(1,"reference completion lost on mode2");
    release dut.reference_idle;release dut.reference_y_valid;release dut.reference_y_out;
    release dut.engine_idle;release dut.engine_y_valid;release dut.engine_y_out;
    release dut.fxlms_idle;release dut.fxlms_y_valid;release dut.fxlms_y_out;

    // Reserved mode must mute even with forced live result activity.
    enable=1;mode=5;repeat(10) @(negedge au);repeat(8) tick();
    if(dut.dac_left_q23!==0 || dut.dac_right_q23!==0 || dut.anc_marker_a2!==0)
      $fatal(1,"reserved mode5 not silent");
    if(dut.live_i.enable!==0) $fatal(1,"reserved mode5 enabled live stream");
    mode=3;
    // Collect baseline, then exercise engine raw-error protection in mode6.
    enable=1;repeat(10) @(negedge au);err=256000;
    repeat(25000) tick();mode=6;repeat(10) @(negedge au);
    repeat(5) tick();
    if(dut.dac_left_q23==0) $fatal(1,"positive gain suppressed valid output");
    err=8000000;tick();repeat(4) @(negedge au);
    if(!dut.engine_trip || dut.dac_left_q23!=0) $fatal(1,"engine guard failed");
    mode=3;repeat(10) @(negedge au);mode=6;repeat(10) @(negedge au);tick();
    if(!dut.engine_trip || dut.dac_left_q23!=0) $fatal(1,"trip lost through idle");
    mode=3;repeat(10) @(negedge au);
    if(!dut.engine_trip) $fatal(1,"diagnostic lost on idle");
    // Reset starts a new session; trace mux selects sampled output channels.
    enable=0;resetn=0;repeat(10) @(negedge pl);resetn=1;repeat(1200) @(negedge pl);
    put(1002,1);enable=1;repeat(10) @(negedge au);tick();
    if(!dut.trace_a2 || dut.record_stream_i.sample_left!==dut.trace_y) $fatal(1,"trace layout mux");
    $display("ANC3_MODES_PASS");$finish;
  end
endmodule
