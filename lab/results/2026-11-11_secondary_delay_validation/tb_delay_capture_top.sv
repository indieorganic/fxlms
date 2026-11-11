`timescale 1ns/1ps
// Real combined top; only PS/DMA block design and clock wizard are stubbed.
module tb_delay_capture_top;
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
  kr260_axil_dma_top #(.ENGINE_UPDATE_OBJECTIVE(`ENGINE_OBJECTIVE)) dut(.clk_25m(pl),.i2s_adc_sdata(1'b0));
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
    if(dut.shat_read_data!==24'h123456) $fatal(1,"Aurras bank readback");
    put(1001,2);repeat(5) @(negedge pl);
    if(dut.shat_read_data!==24'h123400) $fatal(1,"Engine bank readback");
    put(1001,0);
    // Ownership stays with the in-flight core even when software selects another.
    mode=6;force dut.aurras_idle=0;force dut.aurras_y_valid=0;
    force dut.engine_idle=1;force dut.engine_y_valid=0;
    force dut.fxlms_idle=1;force dut.fxlms_y_valid=0;
    #1;if(dut.core_idle || dut.engine_response || !dut.aurras_response) $fatal(1,"aurras->engine lost owner");
    force dut.aurras_idle=1;force dut.aurras_y_valid=1;
    #1;if(!dut.core_y_valid || dut.engine_response) $fatal(1,"draining Aurras valid lost");
    mode=5;force dut.aurras_y_valid=0;force dut.engine_idle=0;
    #1;if(dut.core_idle || !dut.engine_response) $fatal(1,"engine->aurras lost owner");
    release dut.aurras_idle;release dut.aurras_y_valid;release dut.engine_idle;release dut.engine_y_valid;
    release dut.fxlms_idle;release dut.fxlms_y_valid;mode=3;

    // Collect baseline, then exercise actual top-level guard predicate in mode5.
    enable=1;repeat(10) @(negedge au);err=256000;
    repeat(25000) tick();mode=5;repeat(10) @(negedge au);
    repeat(5) tick();
    if(dut.dac_left_q23==0) $fatal(1,"positive gain suppressed valid output");
    err=8000000;tick();repeat(4) @(negedge au);
    if(!dut.engine_trip || dut.dac_left_q23!=0) $fatal(1,"mode5 guard failed");
    mode=6;repeat(10) @(negedge au);tick();
    if(!dut.engine_trip || dut.dac_left_q23!=0) $fatal(1,"trip lost on mode5->6");
    mode=3;repeat(10) @(negedge au);
    if(!dut.engine_trip) $fatal(1,"diagnostic lost on idle");
    // Reset starts a new session; trace mux selects sampled output channels.
    enable=0;resetn=0;repeat(10) @(negedge pl);resetn=1;repeat(1200) @(negedge pl);
    put(1002,1);enable=1;repeat(10) @(negedge au);tick();
    if(!dut.trace_a2 || dut.record_stream_i.sample_left!==dut.trace_y) $fatal(1,"trace layout mux");
    force dut.adc_left_q23=24'sd1234;force dut.adc_right_q23=-24'sd5678;
    force dut.audio_rx_frame_tick=0;force dut.dac_source_left_q23=24'sd111;
    put(1002,2);repeat(10) @(negedge au);
    force dut.audio_rx_frame_tick=1;@(negedge au);force dut.audio_rx_frame_tick=0;
    force dut.dac_source_left_q23=24'sd222;tick();
    if(dut.record_stream_i.sample_left!==24'sd111 || dut.record_stream_i.sample_right!==-24'sd5678) $fatal(1,"DAC/error accepted-command snapshot");
    put(1002,3);repeat(10) @(negedge au);tick();
    if(dut.record_stream_i.sample_left!==24'sd111 || dut.record_stream_i.sample_right!==24'sd1234) $fatal(1,"DAC/reference capture layout");
    put(1002,0);repeat(10) @(negedge au);tick();
    if(dut.record_stream_i.sample_left!==24'sd1234 || dut.record_stream_i.sample_right!==-24'sd5678) $fatal(1,"raw layout restoration");
    $display("DELAY_CAPTURE_TOP_PASS");$finish;
  end
endmodule
