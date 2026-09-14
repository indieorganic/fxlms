`timescale 1ns/1ps
`include "config.svh"
module tb_phase5_id;
  localparam L=`P5_PATH, C=`P5_CTRL, N=`P5_NS;
  bit clk=0; always #6.25 clk=~clk;
  logic rst_n=0, tick=0, start_id=0;
  logic signed [23:0] probe=0,mic=0,y;
  logic idle,done,yvalid;
  logic signed [23:0] pv[0:N-1], mv[0:N-1], zv[0:N-1], ev[0:N-1], sv[0:L-1];
  longint signed gv[0:N-1];
  int cycles,maxcycles=0, fd, r, case_id=3;
  string dir,prefix;
  anc_fxlms_24k_bram #(.PATH_LEN(L),.CTRL_LEN(C)) dut(
    .clk(clk),.rst_n(rst_n),.sample_tick(tick),.start_id(start_id),.start_anc(1'b0),
    .load_shat(1'b0),.shat_load_addr('0),.shat_load_data('0),
    .shat_read_addr('0),.shat_read_data(),.id_done(done),.anc_active(),.idle(idle),
    .probe_in(probe),.mic_in(mic),.x_in('0),.err_in('0),.err_valid(1'b1),.y_out(y),.y_valid(yvalid));
  initial begin
    if (!$value$plusargs("vectors=%s",dir)) $fatal(1,"missing vectors");
    r=$value$plusargs("case=%d",case_id); prefix=$sformatf("%s/s%0d",dir,case_id);
    $readmemh({dir,"/probe_hex.txt"},pv); $readmemh({prefix,"_mic_hex.txt"},mv);
    $readmemh({prefix,"_zhat_hex.txt"},zv); $readmemh({prefix,"_eid_hex.txt"},ev);
    $readmemh({prefix,"_shat_hex.txt"},sv);
    fd=$fopen({prefix,"_gain_int.txt"},"r"); if (!fd) $fatal(1,"missing gain");
    for(int n=0;n<N;n++) if($fscanf(fd,"%d",gv[n])!=1) $fatal(1,"short gain");
    $fclose(fd);
    for(int n=0;n<N;n++) if($isunknown({pv[n],mv[n],zv[n],ev[n]})) $fatal(1,"unknown/short ID vectors");
    for(int k=0;k<L;k++) if($isunknown(sv[k])) $fatal(1,"unknown/short shat vector");
    repeat(5) @(negedge clk); rst_n=1; start_id=1;
    @(negedge clk); start_id=0;
    // KR260 port: anc_fxlms_24k_bram.sv now walks a one-address-per-cycle
    // clear after reset (so its history/coefficient arrays synthesize as
    // real BRAM instead of ~163K LUTs of reset-mux'd flip-flops -- see
    // docs/kr260_fxlms_live_anc_port.md), instead of the original's
    // single-cycle full-array clear. The core latches this start_id pulse
    // and honors it once that walk finishes, but a caller still must not
    // assert sample_tick until idle is observed -- exactly the same
    // contract this file's own DUT header comment already documents
    // ("A caller must not assert sample_tick while the core is busy"),
    // just newly load-bearing now that the post-reset clear takes more
    // than one cycle. The real production wrapper (fxlms_live_stream.sv)
    // already waits for core_idle before ever asserting a tick.
    while(!idle) @(negedge clk);
    for(int n=0;n<N;n++) begin
      probe=pv[n]; mic=mv[n]; tick=1;
      @(negedge clk); tick=0;
      // Inputs may change immediately after acceptance: ID must latch mic.
      probe='x; mic='x; cycles=0;
      // KR260 port: anc_fxlms_24k_bram.sv's ID_DOT/ID_UPDATE now each take
      // one extra pipeline stage per tap (2-stage dot product, 4-cycle
      // update instead of 1-stage/3-cycle) for real BRAM read latency --
      // see docs/kr260_fxlms_live_anc_port.md. Worst case for this
      // testbench's tap counts is ~PATH_LEN+CTRL_LEN*4-ish; 8000 is a
      // generous hang-detection bound, not a tight functional requirement.
      while(!done) begin @(negedge clk); cycles++; if(cycles>8000) $fatal(1,"ID deadline"); end
      if(cycles>maxcycles) maxcycles=cycles;
      if(dut.zhat!==zv[n] || dut.eid!==ev[n] || dut.norm_gain_q23!==gv[n])
        $fatal(1,"ID arithmetic n=%0d z=%0d/%0d e=%0d/%0d gain=%0d/%0d",n,dut.zhat,zv[n],dut.eid,ev[n],dut.norm_gain_q23,gv[n]);
      @(negedge clk); if(done) $fatal(1,"done not pulse");
    end
    for(int k=0;k<L;k++) if(dut.shat[k]!==sv[k]) $fatal(1,"shat[%0d]=%0d expected %0d",k,dut.shat[k],sv[k]);
    $display("PHASE5_ID_PASS case=%0d samples=%0d max_cycles=%0d",case_id,N,maxcycles); $finish;
  end
  initial begin #10s; $fatal(1,"timeout"); end
endmodule
