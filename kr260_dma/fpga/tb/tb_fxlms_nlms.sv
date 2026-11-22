`timescale 1ns/1ps
// NLMS FxLMS bit-exact check through fxlms_core_arbiter (NLMS_ENABLE=1).
// Vectors come from lab/results/2026-11-21_fxlms_nlms/fxlms_model.py, whose
// legacy path matches 144005 board-validated FxLMS replay transactions.
// Each case file: "mode mu n" then n lines "x e y gain pwr". mode 2 = live (p5),
// mode 1 = Phase4 (p4, must ignore mu). Every sample checks y_out, and after the
// core returns idle, the NLMS gain and running xf power, plus the cycle budget.
module tb_fxlms_nlms;
  bit clk=0; always #5 clk=~clk;
  logic rst=0, tick=0, start=0, load=0;
  logic [1:0] mode=2'd3;
  logic [9:0] addr=0;
  logic signed [23:0] coef=0, x=0, e=0;
  logic [23:0] mu=0;
  wire signed [23:0] y; wire idle, yvalid; wire [23:0] gain; wire [63:0] pwr;
  fxlms_core_arbiter #(.DW(24),.PATH_LEN(750),.CTRL_LEN(1050),.NLMS_ENABLE(1'b1)) dut(
    .clk(clk),.rst_n(rst),.mode(mode),.load_shat(load),.shat_load_addr(addr),.shat_load_data(coef),
    .p3_sample_tick(1'b0),.p4_sample_tick(tick),.p5_sample_tick(tick),
    .p3_start_anc(1'b0),.p4_start_anc(start),.p5_start_anc(start),
    .p3_x_in('0),.p4_x_in(x),.p5_x_in(x),.p3_err_in('0),.p4_err_in(e),.p5_err_in(e),
    .p3_err_valid(1'b1),.p4_err_valid(1'b1),.p5_err_valid(1'b1),
    .p5_start_id(1'b0),.p5_probe_in('0),.p5_mic_in('0),
    .shat_read_addr(10'd0),.shat_read_data(),.id_done(),.idle(idle),.y_out(y),.y_valid(yvalid),
    .p5_nlms_mu_q23(mu),.nlms_gain(gain),.xf_pwr(pwr));
  string dir, names[$];
  integer fd, cf, v, n, m, xx, ee, ey, eg, cycles, busy, maxbusy, total=0;
  longint ep;
  initial begin
    if(!$value$plusargs("dir=%s",dir)) $fatal(1,"need +dir");
    names = '{"a_mu001_quietlead","b_mu01","c_stress_mu05","d_mu0_legacy","e_negmu_legacy","f_phase4_ignores_mu","g_gainclamp_maxmu"};
    repeat(10) @(negedge clk); rst=1; wait(idle); @(negedge clk);
    cf=$fopen({dir,"/shat.hex"},"r"); if(!cf) $fatal(1,"missing shat");
    for(int k=0;k<750;k++) begin
      if($fscanf(cf,"%h\n",v)!=1) $fatal(1,"short shat");
      load=1; addr=10'(k); coef=24'(v); @(negedge clk);
    end
    load=0; $fclose(cf);
    foreach(names[i]) begin
      fd=$fopen({dir,"/",names[i],".txt"},"r"); if(!fd) $fatal(1,"missing %s",names[i]);
      if($fscanf(fd,"%d %d %d\n",m,v,n)!=3) $fatal(1,"bad header");
      // Configure while idle, then start a fresh ANC epoch (clears w/x/xf).
      mode=2'(m); mu=24'(v); @(negedge clk); start=1; @(negedge clk); start=0;
      @(negedge clk); wait(idle); maxbusy=0;
      for(int s=0;s<n;s++) begin
        if($fscanf(fd,"%d %d %d %d %d\n",xx,ee,ey,eg,ep)!=5) $fatal(1,"short vectors %s %0d",names[i],s);
        @(negedge clk); x=24'(xx); e=24'(ee); tick=1;
        @(negedge clk); tick=0; cycles=0;
        while(!yvalid && cycles<10000) begin @(negedge clk); cycles++; end
        if(!yvalid || $signed(y)!=ey)
          $fatal(1,"%s y mismatch s=%0d exp=%0d rtl=%0d",names[i],s,ey,$signed(y));
        busy=cycles; while(!idle) begin @(negedge clk); busy++; end
        if(busy>maxbusy) maxbusy=busy;
        if(gain!=24'(eg) || pwr!=64'(ep))
          $fatal(1,"%s gain/pwr mismatch s=%0d exp=%0d/%0d rtl=%0d/%0d",names[i],s,eg,ep,gain,pwr);
      end
      $fclose(fd); total+=n;
      // 100 MHz pl_clk, 24 kHz samples: 4166 cycles available per sample.
      if(maxbusy>3600) $fatal(1,"%s cycle budget exceeded: %0d",names[i],maxbusy);
      $display("NLMS_CASE_PASS %s mode=%0d mu=%0d samples=%0d max_cycles=%0d final_gain=%0d",
               names[i],m,mu,n,maxbusy,gain);
    end
    $display("FXLMS_NLMS_PASS cases=%0d samples=%0d",names.size(),total);
    $finish;
  end
  initial begin #3s; $fatal(1,"timeout"); end
endmodule
