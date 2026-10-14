`timescale 1ns/1ps
// Real live-stream CDC at 24 kHz, C oracle outputs, restart and busy shutdown.
module tb_anc_engine_live;
  logic clk=0, audio_clk=0;
  always #5 clk=~clk;
  always #20.345052083 audio_clk=~audio_clk;
  logic rst_n=0, enable=0, load_shat=0;
  logic [9:0] shat_addr=0;
  logic signed [23:0] shat_data=0, adc_left=0, adc_right=0;
  logic adc_valid=0;
  wire tick,start_anc,idle,y_valid,busy,ao,au,doo,du;
  wire signed [23:0] x,err,y,audio_y;
  wire audio_y_valid;
  wire [31:0] drops;
  integer xs[0:299],es[0:299],ys[0:299];
  integer f,rc,v,c,n,accepted=0,received=0,audio_received=0,cycles=0;
  string path;
  anc_engine_core #(.WEIGHT_Q(14),.LEGACY_PROTECTION(1)) dut(.clk(clk),.rst_n(rst_n),.start_anc(start_anc),.sample_tick(tick),
    .load_shat(load_shat),.shat_addr(shat_addr),.shat_data(shat_data),.x_in(x),.err_in(err),
    .debug_addr(10'd0),.debug_data(),.idle(idle),.y_valid(y_valid),.y_out(y));
  fxlms_live_stream live_i(.clk(clk),.rst_n(rst_n),.enable(enable),
    .audio_clk(audio_clk),.audio_rst_n(rst_n),.adc_left_q23(adc_left),.adc_right_q23(adc_right),
    .adc_frame_valid(adc_valid),.y_out_audio(audio_y),.y_out_audio_valid(audio_y_valid),
    .m_tdata(),.m_tkeep(),.m_tlast(),.m_tvalid(),.m_tready(1'b1),.capture_drop_count(drops),
    .busy(busy),.sample_valid(),.adc_fifo_overflow(ao),.adc_fifo_underflow(au),
    .dac_fifo_overflow(doo),.dac_fifo_underflow(du),.id_enable(1'b0),.record_source_raw(1'b0),
    .core_id_done(1'b0),.core_start_id(),.core_probe_in(),.core_mic_in(),.id_completed(),
    .core_sample_tick(tick),.core_start_anc(start_anc),.core_x_in(x),.core_err_in(err),
    .core_err_valid(),.core_idle(idle),.core_y_out(y),.core_y_valid(y_valid));
  always @(negedge clk) if(rst_n) begin
    if(tick) begin
      if(x!==24'(xs[accepted]*256) || err!==24'(es[accepted]*256))
        $fatal(1,"ADC CDC mismatch at %0d",accepted);
      accepted++; cycles=0;
    end
    if(!idle) begin cycles++; if(cycles>=4096) $fatal(1,"deadline"); end
    if(y_valid) begin
      if(received>=300 || y!==24'(ys[received]*256)) $fatal(1,"live C mismatch sample=%0d y=%0d",received,y);
      received++;
    end
  end
  always @(negedge audio_clk) if(rst_n && audio_y_valid) begin
    if(audio_received>=300 || audio_y!==24'(ys[audio_received]*256)) $fatal(1,"DAC CDC mismatch");
    audio_received++;
  end
  initial begin
    if(!$value$plusargs("vectors=%s",path)) $fatal(1,"missing vectors");
    f=$fopen(path,"r"); if(f==0) $fatal(1,"open vectors");
    repeat(4) @(negedge clk); rst_n=1; wait(idle); @(negedge clk);
    rc=$fscanf(f,"%d %d",c,n); if(rc!=2) $fatal(1,"vector header");
    for(integer k=0;k<750;k++) begin
      rc=$fscanf(f,"%d",v); if(rc!=1) $fatal(1,"shat vector");
      load_shat=1; shat_addr=10'(k); shat_data=24'(v*256); @(negedge clk);
    end
    load_shat=0;
    for(integer k=0;k<1024;k++) rc=$fscanf(f,"%d",v);
    for(integer j=0;j<300;j++) begin
      rc=$fscanf(f,"%d %d %d",xs[j],es[j],ys[j]);
      for(integer k=0;k<12;k++) rc=$fscanf(f,"%d",v);
    end
    for(integer run=0;run<2;run++) begin
      accepted=0; received=0; audio_received=0;
      @(negedge clk); enable=1;
      wait(start_anc); wait(!idle); wait(idle); repeat(3) @(negedge audio_clk);
      for(integer j=0;j<300;j++) begin
        @(negedge audio_clk); adc_left=24'(xs[j]*256); adc_right=24'(es[j]*256); adc_valid=1;
        @(negedge audio_clk); adc_valid=0;
        if(j<299) repeat(1022) @(negedge audio_clk);
      end
      wait(accepted==300); repeat(100) @(negedge clk);
      if(idle) $fatal(1,"shutdown must hit active computation");
      enable=0;
      wait(!busy); repeat(50) @(negedge audio_clk);
      if(received!=300 || audio_received!=300 || ao || au || doo || du || drops)
        $fatal(1,"live delivery/fault check received=%0d audio=%0d",received,audio_received);
    end
    $display("ANC_ENGINE_LIVE_PASS samples=600 restart=PASS busy_shutdown=PASS"); $finish;
  end
  initial begin #40000000; $fatal(1,"live test timeout"); end
endmodule
